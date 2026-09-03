# ─────────────────────────────────────────────
# Module: iam
# Provides: EC2 IAM Role + Instance Profile
#           with SSM + optional S3 read access
# ─────────────────────────────────────────────

resource "aws_iam_role" "ec2" {
  name               = "Wishlist-SSM-Role"
  description        = "IAM role for ${var.project} EC2 instances"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json

  tags = merge(var.tags, { Name = "Wishlist-SSM-Role" })
}

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_instance_profile" "ec2" {
  name = "Wishlist-SSM-Profile"
  role = aws_iam_role.ec2.name

  tags = merge(var.tags, { Name = "Wishlist-SSM-Profile" })
}

# SSM Session Manager — replaces SSH for interactive access
resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.ec2.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# Secrets Manager read — for DB password injection at runtime
resource "aws_iam_role_policy" "secrets" {
  count = var.db_secret_arn != "" ? 1 : 0
  name  = "${var.project}-secrets-read"
  role  = aws_iam_role.ec2.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["secretsmanager:GetSecretValue"]
      Resource = [var.db_secret_arn]
    }]
  })
}
