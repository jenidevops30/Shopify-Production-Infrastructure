# Production Infrastructure Case Study

**Shopify Wishlist Application — AWS Multi-Tier Architecture**

> *This case study covers the infrastructure architecture, technical decisions, and operational outcomes from production work on a Shopify-integrated Wishlist platform. All proprietary code, exact business metrics, and internal configuration details belong to the company. What follows is my account of the infrastructure I owned and the engineering decisions I made.*

---

## Table of Contents

1. [Application Context](#1-application-context)
2. [The Starting Point — What Needed to Change](#2-the-starting-point)
3. [Architecture Overview](#3-architecture-overview)
4. [Compute — EC2 Auto Scaling & Graviton Migration](#4-compute)
5. [Networking — VPC Design & Security](#5-networking)
6. [Load Balancing — ALB Configuration](#6-load-balancing)
7. [Database — RDS MariaDB & Connection Management](#7-database)
8. [Monitoring & Observability](#8-monitoring--observability)
9. [Security](#9-security)
10. [Performance Optimization](#10-performance-optimization)
11. [Production Incidents](#11-production-incidents)
12. [Cost Optimization](#12-cost-optimization)
13. [What I Owned](#13-what-i-owned)
14. [Outcomes](#14-outcomes)
15. [What I Would Do Differently](#15-what-i-would-do-differently)

---

## 1. Application Context

The Wishlist application is a Laravel/PHP platform integrated with the Shopify API. It allows customers of Shopify merchants to save product wishlists, share them, and receive alerts when saved items go on sale. The infrastructure requirements were shaped by two things:

**Shopify integration characteristics:**
- Shopify webhooks deliver burst traffic (product updates, order events) that is unpredictable in timing
- API calls to Shopify's platform are latency-sensitive — slow response from our side caused webhook retries, compounding load
- Merchant onboarding events (new store installs) generate short but sharp traffic spikes

**Laravel/PHP application characteristics:**
- Session state required sticky session consideration at the load balancer
- Database-heavy read patterns (product catalog, wishlist retrieval per page load)
- PHP-FPM worker pool exhaustion under load was a real failure mode
- Laravel's queue workers needed reliable background job processing

---

## 2. The Starting Point

The infrastructure I inherited was functional but not built for the traffic patterns the application had grown into. Key gaps:

**Compute:**
- Fixed fleet of `c5.xlarge` (x86_64) instances — no Auto Scaling
- Capacity decisions were manual. During Shopify sale events, the window between "traffic is rising" and "capacity is online" was 15–20 minutes of human intervention
- Instance right-sizing had never been revisited after initial provisioning

**Networking:**
- Security groups used broad IP CIDR rules rather than resource references
- Database hosts were accessible from broader network segments than necessary
- No separation between public-facing, application, and database subnet tiers

**Load Balancing:**
- No application-layer health checks — the load balancer treated any TCP-responsive instance as healthy, including instances that were running but returning 500 errors

**Database:**
- Single-AZ RDS with manual backup verification
- `max_connections` set to default — no accounting for multi-instance connection consumption
- No Performance Insights or Enhanced Monitoring enabled

**Monitoring:**
- CloudWatch alarms existed but thresholds were not tuned to the application's real SLA
- Alarms fired after users were already experiencing degradation
- No structured log querying — incident diagnosis required SSH and manual log grepping

---

## 3. Architecture Overview

```
Internet
    │
    ▼
┌─────────────────────────────────────────────────────────┐
│  Cloudflare                                             │
│  CDN · DDoS protection · SSL termination · DNS proxy    │
└────────────────────────┬────────────────────────────────┘
                         │
┌────────────────────────▼────────────────────────────────┐
│  Route 53                                               │
│  Alias record → ALB · Health-check DNS failover         │
└────────────────────────┬────────────────────────────────┘
                         │
┌────────────────────────▼────────────────────────────────┐
│  AWS VPC  10.0.0.0/16                                   │
│                                                         │
│  Public Subnets (AZ-a, AZ-b)                           │
│  ┌──────────────────────────────────────────────────┐   │
│  │  Application Load Balancer                       │   │
│  │  HTTPS:443 · HTTP:80→443 redirect                │   │
│  │  Sticky sessions · /health check · TLS 1.3       │   │
│  └───────────────────┬──────────────────────────────┘   │
│                      │                                  │
│  Private App Subnets (AZ-a, AZ-b)                      │
│  ┌───────────────────▼──────────────────────────────┐   │
│  │  EC2 Auto Scaling Group                          │   │
│  │  c6g.xlarge (ARM64 Graviton) · min:1 max:4       │   │
│  │  Laravel/PHP 8.3 · Apache · PHP-FPM              │   │
│  │  NAT Gateway → outbound (Shopify API calls)      │   │
│  └───────────────────┬──────────────────────────────┘   │
│                      │                                  │
│  Private DB Subnets (AZ-a, AZ-b)                       │
│  ┌───────────────────▼──────────────────────────────┐   │
│  │  RDS MariaDB (Multi-AZ)                          │   │
│  │  db.t4g.small · gp3 storage · encrypted          │   │
│  │  Performance Insights · Enhanced Monitoring      │   │
│  └──────────────────────────────────────────────────┘   │
│                                                         │
│  Supporting: IAM · CloudWatch · S3 · Secrets Manager   │
└─────────────────────────────────────────────────────────┘
```

**Traffic flow**: Cloudflare handles CDN, DDoS protection, and initial SSL termination. Route 53 provides DNS failover as a secondary safety net. ALB handles HTTPS termination, health-check-aware routing, and sticky sessions. EC2 instances in private subnets run the application and call Shopify's API outbound via NAT Gateway. RDS lives in isolated DB subnets — no internet route, accessible only from the application security group.

---

## 4. Compute

### EC2 Instance Type — Graviton Migration

The original fleet ran `c5.xlarge` (x86_64, 4 vCPU, 8GB). After reviewing Performance Insights and CloudWatch metrics over 4 weeks, I determined that CPU was the primary bottleneck during spikes (PHP-FPM workers are CPU-bound), memory was consistently underutilized (~35% average), and the workload had no x86-specific dependencies.

Migrated to `c6g.xlarge` (ARM64 Graviton2, 4 vCPU, 8GB):
- Same vCPU/memory profile — no application changes needed
- ~40% lower compute cost per instance-hour
- Graviton2 delivers measurably better performance-per-dollar for PHP workloads

The migration was done by updating the launch template AMI (built new AMI on ARM64, validated with a single instance before ASG rollout) and doing a rolling instance refresh — no downtime.

### Auto Scaling Configuration

Scale-out policy: CPU > 75% for 2 consecutive 1-minute periods → add 1 instance, 300s cooldown
Scale-in policy: CPU < 30% for 10 consecutive 1-minute periods → remove 1 instance, 600s cooldown

The asymmetry is intentional:
- Scale-out is fast and aggressive — err toward capacity under load
- Scale-in is slow and conservative — prevent oscillation (see Incident 1)

`health_check_grace_period = 300` — gives PHP-FPM, Laravel caches, and the health endpoint time to be ready before health checks count toward the fleet.

`health_check_type = "ELB"` — uses ALB health check results, not just EC2 status. An instance that is running but returning 500s is "unhealthy" and gets replaced.

---

## 5. Networking

### VPC Subnet Design — 3 Tiers

```
10.0.0.0/16
├── Public  (10.0.0.0/20,  10.0.16.0/20)  → ALB only
├── Private (10.0.32.0/20, 10.0.48.0/20)  → EC2 ASG, NAT outbound
└── DB      (10.0.64.0/20, 10.0.80.0/20)  → RDS only, no internet route
```

Three tiers across two AZs. The DB tier has no route table association — no outbound internet path at all. This is not just good practice; it means a misconfigured application cannot accidentally make outbound database connections to the wrong host.

### Security Group Design

Security groups are scoped to resource references, not CIDR blocks:

- **ALB SG**: ingress 80/443 from `0.0.0.0/0` — internet-facing by design
- **EC2 SG**: ingress 80/443 from ALB SG only — application servers not directly reachable
- **RDS SG**: ingress 3306 from EC2 SG only — database not reachable from anywhere except app servers

This means if a subnet CIDR changes or an instance moves, the rules stay correct automatically. CIDR-based rules would require manual updates.

### NAT Gateway

Single NAT Gateway in prod (one per AZ in the updated design for HA). EC2 instances need outbound internet access for Shopify API calls, package updates, and SSM Session Manager. The DB subnet has no NAT — RDS does not need outbound internet access.

### Cloudflare + Route 53

Cloudflare sits in front for CDN (static assets cached at edge, reducing ALB and origin load), DDoS protection, and WAF rules specific to Shopify integrations. Route 53 provides health-check-based DNS failover — if the ALB stops responding, Route 53 can route to a maintenance page automatically rather than users seeing a connection timeout.

---

## 6. Load Balancing

### ALB vs NLB Decision

ALB was chosen for three specific reasons:

1. **Path-based routing**: The application had a separate `/admin` interface that needed different target group routing. ALB listener rules handled this without additional infrastructure.
2. **Application-layer health checks**: ALB health checks evaluate HTTP response codes from a specific endpoint (`/health`). TCP-level checks (NLB) cannot distinguish between "port open" and "application ready."
3. **Sticky sessions**: Laravel session state required that a user's requests reach the same instance consistently. ALB duration-based stickiness solved this without requiring shared session storage changes.

### Health Check Tuning

Default health check settings cause slow failure detection. Tuned to:

```
healthy_threshold   = 2    # 2 consecutive passes = healthy
unhealthy_threshold = 3    # 3 consecutive failures = unhealthy
interval            = 15s  # Check every 15 seconds
timeout             = 5s
matcher             = "200" # Strict — only 200 counts as healthy
```

With these settings, an unhealthy instance is detected and removed from rotation within ~45 seconds of failure — not minutes.

### Connection Draining

`deregistration_delay = 60s` — ALB waits 60 seconds before removing a deregistering instance, allowing in-flight requests (including Shopify webhook processing) to complete. Reducing this below 30s caused incomplete webhook processing during deployments.

### HTTP → HTTPS Redirect

HTTP listener redirects to HTTPS with 301. TLS policy set to `ELBSecurityPolicy-TLS13-1-2-2021-06` — enforces TLS 1.2 minimum, prefers TLS 1.3.

---

## 7. Database

### RDS MariaDB — Instance Right-Sizing

Original: `db.t3.large` (2 vCPU, 8GB, x86_64)
After: `db.t4g.small` (2 vCPU, 2GB, ARM64 Graviton)

This was validated using Performance Insights over 30 days. The database was memory-underutilized — the wishlist read patterns were well-served by the query cache and the actual working set fit comfortably in 2GB. CPU was also consistently low (<15% average). Moving to `t4g.small` saved ~61% on RDS cost with no measurable latency change.

### Connection Pooling — ProxySQL

The original incident (see Incident 2) exposed a critical architectural gap: `max_connections` on MariaDB defaults to a value calculated from instance RAM. With multiple application instances × PHP-FPM workers × persistent connections, it was possible to exhaust the connection limit.

Resolution: deployed ProxySQL on a dedicated EC2 instance as a connection multiplexer between the application fleet and RDS. Application instances connect to ProxySQL (which accepts thousands of connections), ProxySQL maintains a small pool to RDS (15–20 connections). Scaling the ASG no longer increases database connection pressure linearly.

### Multi-AZ and Backups

- Multi-AZ: synchronous replication, automatic failover in <2 minutes
- Automated backups: 14-day retention, point-in-time recovery to any 5-minute window
- Backup window: 03:00–04:00 (lowest traffic)
- Enhanced Monitoring: 60-second granularity
- Performance Insights: enabled, 7-day retention

### Key Parameter Tuning

`innodb_buffer_pool_size` set to 70% of available RAM. `wait_timeout` reduced from default 28800s to 300s to reclaim idle connections faster. `slow_query_log` enabled with `long_query_time = 1` — surfaced several N+1 query patterns in the wishlist retrieval path.

---

## 8. Monitoring & Observability

### CloudWatch Dashboards

Single dashboard (`wishlist-production`) covering:
- ALB: request count, p95/p99 latency, 5xx rate, target response time
- ASG: instance count, CPU utilization, scaling events
- RDS: connections, CPU, freeable memory, read/write IOPS, slow queries
- PHP-FPM: active workers (via CloudWatch agent custom metric)

### Alarm Strategy

Alarms are tuned to the application's actual SLA, not AWS defaults:

| Alarm | Threshold | Action |
|---|---|---|
| ALB 5xx rate | >1% for 5 min | SNS → PagerDuty |
| ALB p95 latency | >500ms for 5 min | SNS → Slack |
| ASG CPU high | >75% for 2 min | Scale-out policy |
| ASG CPU low | <30% for 10 min | Scale-in policy |
| RDS connections | >80% of max | SNS → PagerDuty |
| RDS CPU | >80% for 5 min | SNS → Slack |
| RDS freeable memory | <256MB | SNS → PagerDuty |

The RDS connections alarm (Incident 2) was added after the connection exhaustion incident. It now fires before connections are actually exhausted, giving time to act rather than react.

### CloudWatch Logs Insights

Structured logging from Apache and Laravel enabled meaningful queries:

```sql
-- Slowest endpoints (last 1 hour)
fields @timestamp, request_uri, response_time
| filter response_time > 1000
| stats avg(response_time) as avg_ms, count() as hits by request_uri
| sort avg_ms desc | limit 10
```

```sql
-- 5xx errors grouped by endpoint
fields @timestamp, status_code, request_uri
| filter status_code >= 500
| stats count() as errors by request_uri
| sort errors desc
```

This replaced SSH-based log grepping and reduced incident diagnosis time significantly.

---

## 9. Security

### IAM — Least Privilege Instance Profiles

EC2 instances use an instance profile that grants only what the application needs:
- `AmazonSSMManagedInstanceCore` — SSM Session Manager for interactive access (replaces SSH)
- `secretsmanager:GetSecretValue` on the specific DB secret ARN — DB password fetched at boot, not injected via user-data
- `ec2:DescribeTags` — for ASG lifecycle hook detection in bootstrap script

No instance has `AdministratorAccess` or broad `ec2:*` permissions.

### SSM Session Manager — No SSH

SSH is disabled on production instances. All interactive access uses SSM Session Manager, which:
- Requires IAM authentication (no key management)
- Logs all session activity to CloudWatch
- Does not require port 22 open in security groups

### Secrets Manager — DB Credentials

The database password is not in environment variables, `terraform.tfvars`, or user-data scripts. The bootstrap script fetches it from Secrets Manager at runtime using the instance profile. Rotation is handled by Secrets Manager automatically.

### Encryption

- EBS volumes: encrypted at rest (KMS)
- RDS: `storage_encrypted = true`
- Data in transit: TLS 1.2+ enforced at ALB
- S3 buckets: SSE-S3 enabled, public access blocked

### IMDSv2 Enforcement

All launch templates set `http_tokens = "required"` — enforces IMDSv2, preventing SSRF-based credential theft via the metadata endpoint.

---

## 10. Performance Optimization

### Graviton Migration Impact

Migrating from `c5.xlarge` (x86_64) to `c6g.xlarge` (ARM64):
- ~40% compute cost reduction per instance-hour
- Equivalent or better CPU performance for PHP workloads
- No application changes required — PHP 8.3 + Apache run natively on ARM64

Validation process: new ARM64 AMI built and tested on a single instance, traffic gradually shifted via ALB weighted target groups, fleet rolled via ASG instance refresh.

### Apache + PHP-FPM Tuning

- Switched from `mod_php` to PHP-FPM — decouples PHP workers from Apache process count
- `pm.max_children` set based on (available RAM − OS overhead) ÷ per-worker memory footprint
- `pm.process_idle_timeout = 10s` — reclaims idle workers quickly
- `KeepAliveTimeout = 5s` — prevents long-lived idle connections tying up workers

### Cloudflare CDN — Static Asset Offload

Product images, CSS, and JS served from Cloudflare's edge cache. Cache-hit ratio for static assets >85% in steady state. This reduced ALB and EC2 load for asset requests — the backend only receives cache-miss traffic for dynamic content.

### Laravel Production Optimisations (via user-data bootstrap)

```bash
php artisan config:cache   # Compile config into single file
php artisan route:cache    # Pre-compile route table
php artisan view:cache     # Pre-compile Blade templates
php artisan event:cache    # Pre-compile event listeners
```

These eliminate per-request filesystem reads on the most frequently accessed application paths.

---

## 11. Production Incidents

### Incident 1 — Auto Scaling Oscillation During Flash Sale

**Context**: Shopify merchant ran a flash sale event. Traffic spiked 3× baseline within 5 minutes.

**What happened**: The Auto Scaling group scaled out, new instances joined, CPU dropped across the fleet, scale-in triggered, instances were removed, CPU spiked again, repeat. The oscillation caused unhealthy instance churn — instances leaving and joining the target group — which produced elevated ALB 5xx errors (~3% of requests) for 22 minutes.

**Diagnosis**: CloudWatch scaling activity log showed the pattern clearly. Scale-out at t+0, scale-in at t+4min, scale-out again at t+6min. The scale-in cooldown was 180s — shorter than the time new instances took to fully absorb traffic and stabilize fleet CPU.

**Resolution**:
1. Immediately: suspended scale-in via Auto Scaling API to stabilize the fleet
2. Post-event: increased scale-in cooldown to 600s
3. Added `instance_refresh` warm-up period so new instances don't count in ASG metrics until they pass health checks
4. Added CloudWatch alarm on ASG instance count change rate as an early warning signal

**Outcome**: No recurrence in subsequent events. The 22-minute impact window was eliminated.

---

### Incident 2 — RDS Connection Pool Exhaustion

**Context**: Sustained elevated traffic (not a spike) over a ~3 hour window.

**What happened**: Application servers began returning 500 errors. RDS was healthy and reachable. Database connection errors appeared in Laravel logs: `SQLSTATE[HY000] [1040] Too many connections`.

**Diagnosis**:
- `max_connections` on the MariaDB instance: ~150 (calculated from instance RAM)
- Application instances at the time: 3
- PHP-FPM workers per instance: ~20
- Persistent connections per worker: 1
- Total connections at load: 3 × 20 = 60 baseline, spiking to ~140+ under load

With only 10 connections of headroom, any brief spike pushed past the limit.

The root cause was that `max_connections` had never been adjusted after the fleet scaled to multiple instances. It was sized for a single-server deployment.

**Resolution**:
1. Immediate: increased `max_connections` via RDS parameter group (required instance reboot — coordinated during low-traffic window)
2. Short-term: reduced PHP-FPM `pm.max_children` per instance to lower per-instance connection consumption
3. Architectural: deployed ProxySQL as a connection pooler — decoupled application instance count from RDS connection count
4. Monitoring: added RDS connections alarm at 80% of `max_connections`

**Outcome**: Post-ProxySQL, RDS connections stayed at 15–20 regardless of ASG fleet size. The connection limit is no longer a scaling constraint.

---

### Incident 3 — Shopify Webhook Retry Storm

**Context**: A deploy caused the `/webhooks/shopify` endpoint to return 500 for ~8 minutes.

**What happened**: Shopify's webhook delivery system retried failed deliveries exponentially. When the endpoint recovered, ~4,000 queued webhook retries arrived simultaneously, overwhelming the Laravel queue workers and causing database write contention.

**Diagnosis**: CloudWatch showed a sharp spike in RDS write IOPS and a queue depth explosion after the deploy rollback. The pattern was clear in the ALB access logs — thousands of POST requests to `/webhooks/shopify` from Shopify's IP ranges within a 2-minute window.

**Resolution**:
1. Immediate: rate-limited `/webhooks/shopify` at the ALB (WAF rule via Cloudflare) to cap inbound webhook rate
2. Increased queue worker count temporarily via supervisor configuration
3. Post-incident: added webhook idempotency checks to prevent duplicate processing
4. Added Cloudflare rate limit rule as a permanent guard: max 500 req/min to `/webhooks/*` from any single source

**Outcome**: Subsequent deploy incidents did not produce retry storms. The rate limit absorbs burst webhook traffic without impacting the application.

---

## 12. Cost Optimization

### Summary of Changes

| Change | Monthly Savings | Method |
|---|---|---|
| EC2 Graviton migration (c5→c6g) | ~$129 | ARM64 instance pricing |
| RDS right-sizing (t3.large→t4g.small) | ~$125 | Usage analysis via Performance Insights |
| ALB optimization | ~$71 | Reduced LCU consumption via Cloudflare caching |
| NAT Gateway data transfer | ~$21 | Cloudflare edge caching reduced origin requests |
| CloudWatch detailed monitoring | ~$17 | Removed unnecessary detailed monitoring |
| **Total** | **~$363/month** | **~$4,370/year** |

Baseline: $813/month → Optimized: ~$357/month (~56% reduction)

### Approach

Cost analysis was done using AWS Cost Explorer — service-by-service breakdown, then usage-level analysis per service. No change was made without validating that performance was not impacted (Performance Insights, CloudWatch metrics, load testing).

---

## 13. What I Owned

**Direct end-to-end ownership:**
- VPC design, subnets, route tables, IGW, NAT Gateway, security groups
- ALB: listeners, target groups, health check configuration, SSL policy
- EC2: launch templates, AMI management, Auto Scaling group policies, scaling thresholds
- Route 53: DNS records, health checks, routing policies
- Cloudflare: DNS proxy, page rules, rate limiting, SSL settings
- CloudWatch: dashboards, alarms, log groups, Logs Insights
- IAM: instance profiles, roles, Secrets Manager integration
- Production incident diagnosis, resolution, and post-mortem

**Worked alongside others:**
- RDS parameter tuning (primary: DBA; I contributed connection pool and slow query settings)
- Application deployment pipeline (primary: dev team; I provided infrastructure targets and IAM roles)

**Did not own:**
- Application code and business logic
- Database schema design and migrations
- Shopify app configuration (primary: product team)

---

## 14. Outcomes

| Metric | Before | After |
|---|---|---|
| Availability (6-month avg) | ~99.5% | **≥99.9%** |
| p95 response latency | ~420ms | **~190ms** |
| Monthly AWS cost | $813 | **$357** |
| MTTR (production incidents) | ~45 min | **~12 min** |
| Traffic spike handling | Manual | **Automated (3× spike)** |
| RDS connection failures | Recurring | **Zero post-ProxySQL** |

---

## 15. What I Would Do Differently

- **Connection pooling from day one**: ProxySQL should be part of the initial architecture for any multi-instance Laravel deployment. Adding it reactively after an incident is preventable.
- **Webhook rate limiting before go-live**: The retry storm was predictable. Any integration with an external webhook system needs a rate limit guard at the edge.
- **Structured logging from the start**: Retrofitting JSON log format cost time. Starting with structured logs makes CloudWatch Logs Insights useful immediately.
- **Load test before every promotional event**: The ASG oscillation was predictable with a pre-event load test. It should have been on the checklist from day one.
- **AMI pipeline**: Building AMIs manually is slow and error-prone. A Packer pipeline that builds, tests, and publishes AMIs as part of the CI/CD process would have shortened the Graviton migration.

---

*← [README.md](./README.md) · [IMPLEMENTATION.md →](./IMPLEMENTATION.md)*
