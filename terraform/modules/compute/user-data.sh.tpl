#!/bin/bash
set -euo pipefail

AWS_REGION="${aws_region}"
export AWS_REGION

INSTANCE_ID=$(curl -sf http://169.254.169.254/latest/meta-data/instance-id)
ASG_NAME=$(aws ec2 describe-tags \
  --region "$AWS_REGION" \
  --filters "Name=resource-id,Values=$INSTANCE_ID" "Name=key,Values=aws:autoscaling:groupName" \
  --query 'Tags[0].Value' --output text)

# ─── System Setup ───────────────────────────────────────────────────────────
sleep 10
apt-get update -qq
apt-get install -y rsync apache2 php php-mysql php-fpm composer git supervisor

a2enmod rewrite headers deflate expires php8.3

tee /etc/apache2/conf-available/performance.conf > /dev/null << 'EOF'
<IfModule mpm_prefork_module>
    StartServers 8
    MinSpareServers 5
    MaxSpareServers 20
    ServerLimit 64
    MaxRequestWorkers 400
</IfModule>
Timeout 30
KeepAlive On
KeepAliveTimeout 5
MaxKeepAliveRequests 100
<IfModule mod_deflate.c>
    AddOutputFilterByType DEFLATE text/plain text/html text/css application/javascript application/json
</IfModule>
EOF

a2enconf performance
systemctl restart apache2

# ─── Application Deployment ─────────────────────────────────────────────────
APP_DIR="/var/www/html/Wishlist-club"
cd "$APP_DIR"

git checkout ${app_branch}
git pull origin ${app_branch}

composer install --no-dev --optimize-autoloader

cat > .env << EOF
APP_NAME=${app_name}
APP_ENV=${app_env}
APP_KEY=${app_key}
APP_DEBUG=${app_debug}
APP_URL=${app_url}

DB_CONNECTION=mysql
DB_HOST=${db_host}
DB_PORT=3306
DB_DATABASE=${db_name}
DB_USERNAME=${db_username}
DB_PASSWORD=${db_password}
EOF

php artisan config:cache
php artisan route:cache
php artisan view:cache
php artisan optimize

chown -R www-data:www-data storage bootstrap/cache
chmod -R 775 storage bootstrap/cache

systemctl enable apache2 php8.3-fpm supervisor
systemctl restart apache2 php8.3-fpm supervisor

# ─── ASG Lifecycle Signal ───────────────────────────────────────────────────
TIMESTAMP=$(date +%s | tail -c 4)
hostnamectl set-hostname "${project}-$${TIMESTAMP}"

if [[ -n "$ASG_NAME" && "$ASG_NAME" != "None" ]]; then
  HOOK_NAME=$(aws autoscaling describe-lifecycle-hooks \
    --region "$AWS_REGION" \
    --auto-scaling-group-name "$ASG_NAME" \
    --query 'LifecycleHooks[0].LifecycleHookName' --output text 2>/dev/null || echo "")
  if [[ -n "$HOOK_NAME" && "$HOOK_NAME" != "None" ]]; then
    aws autoscaling complete-lifecycle-action \
      --lifecycle-action-result CONTINUE \
      --lifecycle-hook-name "$HOOK_NAME" \
      --auto-scaling-group-name "$ASG_NAME" \
      --instance-id "$INSTANCE_ID" \
      --region "$AWS_REGION" || true
  fi
fi

echo "$(date -u): Bootstrap completed successfully" >> /var/log/user-data.log
