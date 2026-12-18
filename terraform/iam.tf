# ================= Part A: EKS cluster and node roles (brief 2.2) =================

# --- Cluster role: assumed by the EKS service (control plane) ---
resource "aws_iam_role" "cluster" {
  name = "bedrock-eks-cluster-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "eks.amazonaws.com" } # WHO: the EKS service
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy_attachment" "cluster" {
  role       = aws_iam_role.cluster.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonEKSClusterPolicy" # WHAT: EKS's documented policy
}

# --- Node role: assumed by the EC2 worker nodes ---
resource "aws_iam_role" "node" {
  name = "bedrock-eks-node-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" } # WHO: EC2 instances
      Action    = "sts:AssumeRole"
    }]
  })
}

# The three policies EKS documents for nodes
resource "aws_iam_role_policy_attachment" "node" {
  for_each = toset([
    "arn:aws:iam::aws:policy/AmazonEKSWorkerNodePolicy",          # join the cluster
    "arn:aws:iam::aws:policy/AmazonEKS_CNI_Policy",               # give pods VPC IPs
    "arn:aws:iam::aws:policy/AmazonEC2ContainerRegistryReadOnly", # pull images from ECR
  ])
  role       = aws_iam_role.node.name
  policy_arn = each.value
}
# ================= Part B: Load Balancer Controller role (brief 2.2) =================

# The controller's own policy, from iam_policy.json for v3.7.1 (must match the Helm chart)
resource "aws_iam_policy" "lbc" {
  name   = "bedrock-lbc-policy"
  policy = file("${path.module}/policies/lbc-iam-policy-v3.7.1.json")
}

# Role bedrock-lbc: assumed through EKS Pod Identity (brief 2.2 and 4.1, check APP-02)
resource "aws_iam_role" "lbc" {
  name = "bedrock-lbc"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" } # WHO: EKS Pod Identity
      Action    = ["sts:AssumeRole", "sts:TagSession"]
    }]
  })
}

resource "aws_iam_role_policy_attachment" "lbc" {
  role       = aws_iam_role.lbc.name
  policy_arn = aws_iam_policy.lbc.arn
}
# ================= Part C: read-only developer user (brief Stage 5) =================

resource "aws_iam_user" "dev_view" {
  name = "bedrock-dev-view"

  # Let terraform destroy delete the user even though its access key and
  # console password were created by hand (outside Terraform).
  force_destroy = true
}

# ReadOnlyAccess, and nothing else (brief Stage 5, check DEV-01)
resource "aws_iam_user_policy_attachment" "dev_view" {
  user       = aws_iam_user.dev_view.name
  policy_arn = "arn:aws:iam::aws:policy/ReadOnlyAccess"
}
# ================= Part D: GitHub Actions OIDC (brief 6.1) =================

# Tells AWS to trust tokens signed by GitHub Actions (brief 6.1)
resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"] # the audience (aud) tokens must carry
}

# Role the pipelines assume (brief 6.1, check CI-02)
resource "aws_iam_role" "github_actions" {
  name = "bedrock-github-actions"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = aws_iam_openid_connect_provider.github.arn } # WHO: GitHub-signed tokens
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
        }
        StringLike = {
          "token.actions.githubusercontent.com:sub" = [
            "repo:Reetah123/project-bedrock:*",                      # brief 6.1 format (classic)
            "repo:Reetah123@241304251/project-bedrock@1499425480:*", # GitHub's immutable format for this repo
          ]
        }
      }
    }]
  })
}
# Brief 6.1: "For this exam the role may have AdministratorAccess"
resource "aws_iam_role_policy_attachment" "github_actions" {
  role       = aws_iam_role.github_actions.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}