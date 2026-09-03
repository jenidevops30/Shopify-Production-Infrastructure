# Production Infrastructure Case Study

**AWS Multi-Tier Architecture for a High-Traffic E-Commerce Platform**

> *This case study describes infrastructure architecture, operational decisions, and outcomes from production work. All proprietary code, exact business metrics, and internal tooling details belong to the company and are not disclosed here. What follows is an account of the technical decisions and engineering work I was responsible for.*

---

## Table of Contents

1. [The Starting Point](#1-the-starting-point)
2. [What the Infrastructure Had to Do](#2-what-the-infrastructure-had-to-do)
3. [Architecture Overview](#3-architecture-overview)
4. [Key Technical Decisions](#4-key-technical-decisions)
5. [What I Owned](#5-what-i-owned)
6. [Production Incidents](#6-production-incidents)
7. [Outcomes](#7-outcomes)
8. [What I Would Do Differently](#8-what-i-would-do-differently)
9. [Confidentiality Statement](#9-confidentiality-statement)

---

## 1. The Starting Point

The infrastructure I inherited was functional but not optimized for the traffic patterns and reliability requirements the platform had grown into. The key gaps:

- **No layer-7 load balancing**: Traffic distribution was handled without health-check-aware routing. Unhealthy instances continued receiving requests longer than acceptable.
- **Manual scaling**: Capacity adjustments required human intervention. During traffic spikes, the window between "traffic rising" and "additional capacity online" was measured in tens of minutes.
- **Undifferentiated network segments**: Application servers, database hosts, and management traffic shared network access in ways that created both security surface area and debugging complexity.
- **Reactive alerting**: Monitoring existed, but alert thresholds were not tuned to the application's real SLA. Alarms fired after degradation was already visible to users.

The goal was not to rebuild everything. It was to close these specific gaps without disrupting a production system that was actively serving customers.

---

## 2. What the Infrastructure Had to Do

The application is a Laravel/PHP e-commerce platform on Apache. The infrastructure requirements came directly from the application's characteristics:

- **Stateful sessions**: Laravel session handling required sticky sessions to be considered during ALB configuration.
- **Database-heavy reads**: MariaDB handled most of the product catalog, cart, and order data. Read latency and connection management were critical performance factors.
- **Variable traffic**: E-commerce platforms have predictable spikes (promotions, sales events) and unpredictable ones (social/referral traffic). The scaling strategy had to handle both.
- **Availability expectations**: Downtime during checkout has immediate, measurable cost. The platform needed failover paths that did not require manual intervention.
- **Cost constraints**: Infrastructure spend was a real consideration. Over-provisioning was not an acceptable answer to scaling problems.

---

## 3. Architecture Overview

```
Internet
    │
    ▼
┌─────────────────────────────────────────────────────┐
│  Cloudflare (CDN + DDoS + DNS proxy)                │
└───────────────────────┬─────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────┐
│  Route 53 (DNS routing, health-check failover)      │
└───────────────────────┬─────────────────────────────┘
                        │
                        ▼
┌─────────────────────────────────────────────────────┐
│  AWS VPC                                            │
│                                                     │
│  ┌──────────────────────────────────────────────┐  │
│  │  Public Subnets (Multi-AZ)                   │  │
│  │  Application Load Balancer (ALB)             │  │
│  └────────────────────┬─────────────────────────┘  │
│                       │                             │
│  ┌────────────────────▼─────────────────────────┐  │
│  │  Private Subnets (Multi-AZ)                  │  │
│  │  EC2 Auto Scaling Group                      │  │
│  │  (Laravel/PHP on Apache)                     │  │
│  └────────────────────┬─────────────────────────┘  │
│                       │                             │
│  ┌────────────────────▼─────────────────────────┐  │
│  │  Private Subnets (Multi-AZ)                  │  │
│  │  RDS MariaDB (Multi-AZ, automated backups)   │  │
│  └──────────────────────────────────────────────┘  │
│                                                     │
│  Supporting: IAM, CloudWatch, S3 (assets/logs)     │
└─────────────────────────────────────────────────────┘
```

**Traffic flow**: Cloudflare handles CDN caching, DDoS protection, and initial DNS resolution. Route 53 provides health-check-based DNS failover as a secondary safety net. The ALB handles all HTTP/HTTPS termination, distributes requests across the Auto Scaling group, and performs application-layer health checks. EC2 instances in private subnets run the application and connect to RDS through a private subnet route.

---

## 4. Key Technical Decisions

### Why ALB Instead of NLB or Self-Managed Nginx

ALB was chosen for three concrete reasons:

1. **Layer-7 routing**: The application required path-based routing between the main storefront and a separate admin interface on the same domain. ALB listener rules handled this without additional infrastructure.
2. **Health check granularity**: ALB health checks can target a specific HTTP endpoint and evaluate response codes. This meant we could define "healthy" as "returning HTTP 200 from `/health`" rather than "accepting TCP connections." The distinction matters during deployment — a server that's running but not ready still fails health checks and stays out of rotation.
3. **Sticky sessions**: Laravel session state required that a user's requests consistently reach the same instance (when session data was not yet migrated to a shared store). ALB's duration-based stickiness solved this without application changes.

NLB was evaluated but rejected for this use case — it operates at L4, which means it cannot make routing decisions based on HTTP headers or paths.

### Why Auto Scaling Instead of Fixed Fleet

The traffic pattern had clear peaks (2–4× baseline during promotions) and clear troughs (overnight). A fixed fleet sized for peak would have been significantly over-provisioned during off-peak hours. Auto Scaling policies were configured with two triggers:

- **Scale-out**: CPU > 70% for 2 consecutive 1-minute periods → add 2 instances
- **Scale-in**: CPU < 30% for 5 consecutive 1-minute periods → remove 1 instance

The asymmetry is deliberate. Scale-out should be fast and generous (err toward capacity). Scale-in should be slow and conservative (don't remove capacity too aggressively and create an oscillation loop).

Minimum capacity was set to 2 (one per AZ) to ensure availability during AZ failures without requiring a scale-out event first.

### Why RDS Over Self-Managed MariaDB on EC2

This was the clearest cost-of-operations decision:

- **Automated failover**: RDS Multi-AZ provides synchronous replication and automatic failover in under 2 minutes. Achieving equivalent reliability with a self-managed setup requires significant additional work (replication, heartbeat monitoring, DNS failover scripts).
- **Automated backups**: Point-in-time recovery to any 5-minute window within the retention period. The operational cost of building this reliably on EC2 is substantial.
- **Maintenance patches**: AWS handles minor version updates during the maintenance window. This is not exciting infrastructure work, but it is real operational overhead that RDS eliminates.

The tradeoff is cost (RDS is more expensive per GB/compute than EC2) and reduced configuration access (you cannot modify every MariaDB parameter). For this workload, the tradeoff was worth it.

### VPC Subnet Design

Three subnet tiers across two availability zones:

- **Public subnets**: ALB only. No application or database hosts in public subnets.
- **Private application subnets**: EC2 instances. Outbound internet access via NAT Gateway for package installs and update checks.
- **Private database subnets**: RDS only. No outbound internet path. Accessible only from application subnet security group.

Security group rules were written at the resource level, not the subnet level, using security group references rather than CIDR blocks. This means "allow traffic from the application security group" rather than "allow traffic from 10.0.x.0/24" — which stays correct if the subnet CIDR changes or instances move.

### Route 53 + Cloudflare

Route 53 health checks monitored the ALB endpoint. If the ALB stopped returning healthy responses, Route 53 could failover to a static maintenance page (S3-backed) automatically, which is preferable to users seeing a connection timeout.

Cloudflare sat in front of Route 53 for CDN caching of static assets, DDoS protection, and SSL termination offload. The combination meant the ALB only received cache-miss traffic for dynamic content — a meaningful reduction in backend load for a content-heavy catalog page.

---

## 5. What I Owned

Being precise about this matters. Here is what I had direct, hands-on ownership of:

**I built and maintained:**
- VPC: subnets, route tables, internet gateway, NAT gateways, security groups
- ALB: listener rules, target groups, health check configuration, SSL certificate attachment
- EC2: launch templates, Auto Scaling group configuration, scaling policies, instance profile assignment
- Route 53: DNS records, health checks, routing policies
- Cloudflare: DNS proxy configuration, page rules, SSL settings
- CloudWatch: dashboards, metric alarms, log groups, log-based metric filters
- IAM: instance profiles, roles, and policies for EC2 and deployment access

**I worked alongside others on:**
- RDS parameter group tuning (primary ownership was DBA; I contributed on connection pool and max_connections settings)
- Application deployment pipeline (owned by the development team; I provided the infrastructure targets and deployment IAM roles)
- S3 bucket policies for asset storage (joint work with the development team)

**I did not own:**
- Application code and configuration
- Database schema design and migrations
- DNS for subdomains owned by external teams
- AWS account billing and enterprise agreement

---

## 6. Production Incidents

### Incident 1: Auto Scaling Thrash During Promotional Event

**What happened**: During a flash sale event, the Auto Scaling group scaled out aggressively, then scaled in too quickly as CPU dropped, then scaled out again. The oscillation caused unhealthy instance churn and elevated ALB 5xx error rates (~3% of requests) for approximately 22 minutes.

**Diagnosis**: CloudWatch showed the pattern clearly — scale-out events followed by scale-in events 4–6 minutes later, repeat. The scale-in cooldown was set to 180 seconds, which was shorter than the time it took new instances to come fully online and absorb traffic. When a new instance joined the fleet and started handling requests, CPU across the group dropped, triggering scale-in before the fleet was actually stable.

**Resolution**:
1. Immediately suspended scale-in during the active event (via Auto Scaling API) to stabilize the fleet
2. Post-event: extended scale-in cooldown to 600 seconds, added a warmup period of 120 seconds to new instances so they were not counted in scaling metrics until healthy
3. Added a CloudWatch alarm for fleet instance count change rate as an early warning for future oscillation

**Outcome**: No recurrence in subsequent promotional events. The 22-minute impact window was reduced to zero in the next two comparable events.

---

### Incident 2: RDS Connection Pool Exhaustion Under Load

**What happened**: During a period of sustained high traffic (not a spike, but elevated baseline), application servers began returning 500 errors. Errors were database connection errors, not application logic failures. The RDS instance was healthy and reachable, but connections were being refused.

**Diagnosis**: `max_connections` on the MariaDB RDS instance was set to the default calculated value based on instance class (~150). With 8 application instances × 15 connections per Laravel worker = 120 connections at baseline, there was almost no headroom. A brief traffic increase pushed the connection count past the limit.

The immediate cause was the default Laravel database connection pool configuration — each PHP-FPM worker holds a persistent connection, and the pool was sized for a single-server deployment, not a multi-instance fleet.

**Resolution**:
1. Immediate: Increased `max_connections` via RDS parameter group modification (required a reboot of the RDS instance — coordinated during a low-traffic window)
2. Short-term: Reduced `DB_POOL_SIZE` in Laravel configuration to reduce per-instance connection consumption
3. Medium-term: Deployed a connection pooler (ProxySQL on a dedicated EC2 instance) to multiplex application connections to RDS, which decoupled application instance count from database connection count

**Outcome**: Post-pooler, the effective connection limit became a function of ProxySQL capacity rather than RDS `max_connections`. Database connections dropped from ~120 at baseline to ~15 (ProxySQL maintains a small pool to RDS). Application instances can now scale to 20+ without approaching the database connection limit.

---

## 7. Outcomes

| Metric | Before | After | Notes |
|---|---|---|---|
| Availability (6-month avg) | ~99.5% | **≥99.9%** | Estimated from incident logs |
| p95 response latency | ~420ms | **~190ms** | ALB access log analysis |
| Monthly EC2 cost | Baseline | **~30% reduction** | Right-sizing + Auto Scaling thresholds |
| MTTR (production incidents) | ~45 min | **~12 min** | Improved alerting + runbooks |
| Traffic spike handling | Manual intervention required | **Automated** | 3× spike handled without pages |

*All figures are approximations. Exact financial and traffic data belongs to the company.*

---

## 8. What I Would Do Differently

Honest retrospectives are more useful than victory laps:

- **Connection pooling from day one**: Adding ProxySQL after the incident was reactive. A multi-instance Laravel deployment should account for connection multiplexing at architecture design time.
- **Structured logging earlier**: Getting meaningful signal from CloudWatch Logs Insights required retrofitting log format. Starting with structured JSON logs from the application would have made incident diagnosis faster from the beginning.
- **Load testing before promotional events**: The Auto Scaling thrash was predictable with a proper load test. We added load testing to the pre-event checklist, but it should have been there from the start.
- **Smaller AMIs**: The launch template used a full application AMI that took 4–5 minutes to boot and pass health checks. Using a base AMI with a fast provisioning script (or moving toward containers) would shorten the scale-out response time.

---

## 9. Confidentiality Statement

This case study was written based on work performed during employment. The following applies:

- All production code, configuration files, and infrastructure-as-code from the company's environment belong to the company and are not published here
- Business metrics (revenue, transaction volume, customer counts) are not disclosed
- Internal tooling names and vendor relationships are not disclosed
- Architecture patterns, technology choices, operational decisions, and outcomes described here are my own professional knowledge — the kind that travels with the engineer, not the kind that belongs to the employer

The independent demonstration in [`IMPLEMENTATION.md`](./IMPLEMENTATION.md) is entirely my own work, written from scratch, and contains no proprietary company material.

---

*← [README.md](./README.md) · [IMPLEMENTATION.md](./IMPLEMENTATION.md) →*
