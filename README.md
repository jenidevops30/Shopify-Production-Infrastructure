# Shopify Wishlist — Production AWS Infrastructure

**DevOps Engineer · AWS Infrastructure · High-Availability E-Commerce Systems**

---

## What This Is

This portfolio documents my hands-on production experience managing the AWS infrastructure for a **Shopify-integrated Wishlist application** — a Laravel/PHP platform that connects to Shopify's API to let customers save, manage, and share product wishlists across storefronts.

The infrastructure ran real merchant traffic: seasonal spikes, promotional surges, Shopify webhook floods, and the kind of operational pressure where checkout latency directly affects conversion rates.

This is not a tutorial rebuild. It is a documented account of infrastructure I owned, improved, broke, fixed, and made more reliable over time.

---

## What I Owned

| Domain | My Responsibility |
|---|---|
| **Compute** | EC2 launch templates, Auto Scaling groups, Graviton (ARM64) migration |
| **Networking** | VPC design, subnet tiers, security groups, NACLs, NAT Gateway |
| **Load Balancing** | ALB configuration, target groups, health checks, sticky sessions |
| **DNS & CDN** | Route 53 routing policies, Cloudflare proxy, SSL termination |
| **Database** | RDS MariaDB (Multi-AZ), connection pooling, parameter tuning |
| **Monitoring** | CloudWatch dashboards, alarms, Logs Insights queries, runbooks |
| **Security** | IAM roles, instance profiles, security group design, SSM access |
| **Cost** | Right-sizing, Graviton migration, Auto Scaling threshold tuning |
| **Incidents** | Production diagnosis, root cause analysis, prevention |

---

## Key Production Outcomes

- **Availability**: ≥99.9% uptime sustained over 6 months including peak Shopify sale events
- **Latency**: p95 response time reduced ~55% (420ms → 190ms) via ALB tuning + connection pool optimization
- **Cost**: Monthly AWS spend reduced ~56% ($813 → $357) — EC2 Graviton migration + RDS right-sizing
- **Scaling**: Auto Scaling handled a 3× traffic spike during a flash sale with zero manual intervention
- **MTTR**: Mean time to recovery reduced from ~45 min to under 12 min through CloudWatch alarm tuning and runbook coverage

*Figures are approximate. Exact business data belongs to the company.*

---

## Two Tracks

| Track | What it is | Link |
|---|---|---|
| **Case study** | Production architecture, decisions, and incidents | [`PROJECT.md`](./PROJECT.md) |
| **Demo** | Deployable Terraform + step-by-step guide | [`IMPLEMENTATION.md`](./IMPLEMENTATION.md) |
| **Terraform** | Working IaC — modules for networking, ALB, ASG, RDS, IAM | [`terraform/`](./terraform/) |

The case study explains the *why* behind every major decision. The Terraform is the *how* — deployable, production-hardened, and built to reflect the same patterns used in production.

---

## Technology Stack

```
Internet → Cloudflare (CDN + DDoS) → Route 53 (DNS failover)
        → ALB (L7 routing, health checks, SSL termination)
        → EC2 Auto Scaling Group (Laravel/PHP on Apache, Graviton ARM64)
        → RDS MariaDB (Multi-AZ, Performance Insights, automated backups)

Supporting: IAM · CloudWatch · S3 · SSM Session Manager · Secrets Manager
```

---

## Navigate This Portfolio

- **2 minutes** → You're reading it. Key outcomes and ownership are above.
- **10 minutes** → [`PROJECT.md`](./PROJECT.md) — full architecture, decisions, incidents, and outcomes.
- **Hands-on** → [`IMPLEMENTATION.md`](./IMPLEMENTATION.md) — deploy the same infrastructure yourself.
- **Code review** → [`terraform/`](./terraform/) — VPC, ALB, ASG, RDS modules ready to inspect.

---

**Jeni Patel** · DevOps Engineer · [LinkedIn](https://www.linkedin.com/in/jeni-patel-devops-engg) · pjeni3095@gmail.com

*Production work was performed under employment. Architecture, decisions, and outcomes are my professional knowledge. No proprietary code or company data is published here.*
