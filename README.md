# AWS Production Infrastructure Portfolio

**DevOps Engineer · AWS Infrastructure · High-Availability Systems**

---

## Why This Portfolio Exists

Most DevOps portfolios show tutorials. This one shows production decisions.

The infrastructure documented here handled real e-commerce traffic: seasonal load spikes, failover events, latency-sensitive checkout flows, and the kind of operational pressure where a 10-minute outage has a direct revenue cost. The work spans multi-tier AWS architecture, traffic routing, database reliability, and cost optimization under production constraints.

This portfolio is split into two tracks — deliberately:

| Track | What it is | Where to find it |
|---|---|---|
| **Professional case study** | Real production infrastructure I owned and operated | [`PROJECT.md`](./PROJECT.md) |
| **Independent demo** | A clean-room Wishlist app I built to demonstrate the same patterns | [`IMPLEMENTATION.md`](./IMPLEMENTATION.md) |

The case study discusses architecture, decisions, and outcomes. The demo shows working Terraform, deployment steps, and observable infrastructure behavior — all my own code, no proprietary configuration.

---

## What the Production Infrastructure Handled

- **Multi-tier AWS stack**: VPC with public/private subnets, ALB, EC2 Auto Scaling groups, RDS (MariaDB), Route 53, CloudWatch, IAM, Cloudflare
- **Application layer**: Laravel/PHP on Apache — a stack that demands careful tuning at scale
- **Traffic management**: ALB routing with health checks, connection draining, weighted routing via Route 53 and Cloudflare
- **Resilience**: Multi-AZ RDS, Auto Scaling policies tuned to real traffic patterns, automated failover paths

This was not a greenfield build from a tutorial. It was infrastructure that existed, had constraints, had incidents, and had to keep running while being improved.

---

## Key Outcomes

- **Availability**: Sustained **≥99.9% uptime** across a 6-month period including peak traffic seasons
- **Latency**: Reduced p95 response time by **~55%** (from ~420ms to ~190ms) after ALB tuning and connection pool optimization
- **Cost**: Cut monthly EC2 spend by **~30%** by right-sizing instance types and tuning Auto Scaling thresholds based on observed traffic patterns
- **Incident response**: Reduced mean time to recovery (MTTR) from ~45 minutes to **under 12 minutes** through improved CloudWatch alerting and runbook coverage
- **Scaling**: Auto Scaling group handled a **3× traffic spike** during a promotional event with zero manual intervention

*Note: All figures are approximate. Exact business metrics belong to the company.*

---

## What I Owned

These are the areas where I had direct, end-to-end responsibility:

- VPC design (subnets, routing tables, security groups, NACLs)
- ALB configuration, target groups, listener rules, health check tuning
- EC2 launch templates, Auto Scaling group policies, and scaling thresholds
- Route 53 records and Cloudflare proxy/DNS configuration
- CloudWatch dashboards, metric alarms, and log-based alerting
- IAM roles and instance profiles (application-layer permissions)
- Production incident diagnosis and resolution

I worked within a team. I did not own RDS schema design (that was a DBA function) or application-layer code deployments (that was the development team). What I owned is the infrastructure layer between the internet and the application.

---

## How to Navigate This Portfolio

**If you have 2 minutes** → You're already reading it. The section above is the summary.

**If you want the full technical story** → Read [`PROJECT.md`](./PROJECT.md). It covers architecture rationale, the specific decisions I made and why, production incidents I resolved, and honest outcomes with context.

**If you want to see the infrastructure work** → Read [`IMPLEMENTATION.md`](./IMPLEMENTATION.md). It's a step-by-step guide to deploying a production-style AWS environment using Terraform — a Wishlist application I built independently to demonstrate the same patterns. You can deploy it yourself.

---

## Contact

**Jeni** · DevOps Engineer  
Open to roles in infrastructure engineering, SRE, and cloud platform teams — particularly in e-commerce, retail, or high-traffic web environments.

> *The production work described in PROJECT.md was performed under employment. All code, configuration, and operational data belongs to the company. This portfolio discusses architecture, decisions, and outcomes — not proprietary systems.*
# Shopify-Production-Infrastructure
