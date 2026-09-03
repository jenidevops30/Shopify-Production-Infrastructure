#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# EC2 Bootstrap Script — Wishlist Laravel Application
# Rendered by Terraform templatefile(); variables injected:
#   db_host, db_name, db_username, db_secret_arn, app_env, app_url
#
# DB password is fetched from AWS Secrets Manager at runtime —
# NOT injected as plaintext (plaintext in user-data is visible
# in the EC2 console and instance metadata).
# ─────────────────────────────────────────────────────────────
set -euo pipefail

LOG="/var/log/user-data.log"
exec > >(tee -a "$LOG") 2>&1

echo "=== Bootstrap started at $(date) ==="

# ── Metadata (IMDSv2) ──────────────────────────────────────────
TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 21600")
INSTANCE_ID=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/instance-id)
AWS_REGION=$(curl -s -H "X-aws-ec2-metadata-token: $TOKEN" \
  http://169.254.169.254/latest/meta-data/placement/region)
export AWS_REGION

echo "Instance: $INSTANCE_ID  Region: $AWS_REGION"

# ── Fetch DB password from Secrets Manager ────────────────────
# The IAM instance profile grants secretsmanager:GetSecretValue
# for this specific secret ARN — no plaintext in user-data.
DB_PASSWORD=$(aws secretsmanager get-secret-value \
  --secret-id "${db_secret_arn}" \
  --region "$AWS_REGION" \
  --query 'SecretString' \
  --output text | python3 -c "import sys,json; print(json.load(sys.stdin)['password'])")

# ── System packages ────────────────────────────────────────────
apt-get update -qq
apt-get install -y -qq \
  apache2 php8.3 php8.3-mysql php8.3-fpm php8.3-mbstring \
  php8.3-xml php8.3-curl php8.3-zip \
  composer git supervisor awscli curl

# ── Apache modules ─────────────────────────────────────────────
a2enmod rewrite headers deflate expires proxy_fcgi setenvif
a2enconf php8.3-fpm
a2dismod php8.3  # Use FPM not mod_php for better performance

tee /etc/apache2/conf-available/performance.conf > /dev/null << 'EOF'
Timeout 30
KeepAlive On
KeepAliveTimeout 5
MaxKeepAliveRequests 100

<IfModule mod_deflate.c>
    AddOutputFilterByType DEFLATE text/plain text/html text/css application/javascript application/json
</IfModule>

<IfModule mod_expires.c>
    ExpiresActive On
    ExpiresByType image/png "access plus 1 month"
    ExpiresByType text/css  "access plus 1 week"
    ExpiresByType application/javascript "access plus 1 week"
</IfModule>
EOF

a2enconf performance
systemctl enable apache2 php8.3-fpm
systemctl restart apache2 php8.3-fpm

# ── Application deploy ─────────────────────────────────────────
APP_DIR="/var/www/html/Wishlist-club"

if [ ! -d "$APP_DIR" ]; then
  echo "ERROR: App directory $APP_DIR not found. Ensure AMI has the application pre-installed."
  exit 1
fi

cd "$APP_DIR"
git fetch origin
git checkout laravel-12
git pull origin laravel-12

composer install --no-dev --optimize-autoloader --no-interaction

# ── Environment configuration ──────────────────────────────────
cat > .env << EOF
APP_NAME=Wishlist
APP_ENV=${app_env}
APP_KEY=
APP_DEBUG=false
APP_URL=${app_url}
LOG_CHANNEL=stderr

DB_CONNECTION=mysql
DB_HOST=${db_host}
DB_PORT=3306
DB_DATABASE=${db_name}
DB_USERNAME=${db_username}
DB_PASSWORD=$DB_PASSWORD

CACHE_DRIVER=file
SESSION_DRIVER=file
QUEUE_CONNECTION=sync
EOF

# Remove DB_PASSWORD from shell environment after writing .env
unset DB_PASSWORD

# Generate app key if not already set
php artisan key:generate --force

# Laravel production optimisations
php artisan config:cache
php artisan route:cache
php artisan view:cache
php artisan event:cache
php artisan migrate --force

# ── Permissions ────────────────────────────────────────────────
chown -R www-data:www-data storage bootstrap/cache
chmod -R 775 storage bootstrap/cache

# ── Services ───────────────────────────────────────────────────
systemctl enable apache2 php8.3-fpm supervisor
systemctl start apache2 php8.3-fpm supervisor

# ── Hostname ───────────────────────────────────────────────────
SHORT_ID=$(echo "$INSTANCE_ID" | tail -c 5)
hostnamectl set-hostname "Wishlist-$${SHORT_ID}"

# ── ASG Lifecycle Hook ─────────────────────────────────────────
ASG_NAME=$(aws ec2 describe-tags \
  --region "$AWS_REGION" \
  --filters "Name=resource-id,Values=$INSTANCE_ID" \
            "Name=key,Values=aws:autoscaling:groupName" \
  --query 'Tags[0].Value' \
  --output text 2>/dev/null || echo "")

if [ -n "$ASG_NAME" ] && [ "$ASG_NAME" != "None" ]; then
  HOOK_NAME=$(aws autoscaling describe-lifecycle-hooks \
    --region "$AWS_REGION" \
    --auto-scaling-group-name "$ASG_NAME" \
    --query 'LifecycleHooks[0].LifecycleHookName' \
    --output text 2>/dev/null || echo "")

  if [ -n "$HOOK_NAME" ] && [ "$HOOK_NAME" != "None" ]; then
    aws autoscaling complete-lifecycle-action \
      --lifecycle-action-result CONTINUE \
      --lifecycle-hook-name "$HOOK_NAME" \
      --auto-scaling-group-name "$ASG_NAME" \
      --instance-id "$INSTANCE_ID" \
      --region "$AWS_REGION" || true
  fi
fi

echo "=== Bootstrap completed at $(date) ==="
