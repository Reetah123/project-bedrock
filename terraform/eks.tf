# ================= EKS cluster (brief 2.2 + Section 2, checks INF-04, INF-05) =================
resource "aws_eks_cluster" "main" {
  name     = "project-bedrock-cluster"
  version  = "1.37"
  role_arn = aws_iam_role.cluster.arn # Part A cluster role

  vpc_config {
    subnet_ids              = aws_subnet.private[*].id # control-plane network interfaces go in private subnets
    endpoint_public_access  = true                     # brief: "public endpoint on" (your laptop's kubectl)
    endpoint_private_access = true                     # nodes reach the API inside the VPC
  }

  access_config {
    authentication_mode                         = "API" # brief: access entries only, no aws-auth ConfigMap
    bootstrap_cluster_creator_admin_permissions = true  # brief hint: whoever creates the cluster (you) gets admin
  }

  upgrade_policy {
    support_type = "STANDARD" # brief: avoids extended-support pricing (Section 5)
  }

  enabled_cluster_log_types = ["api", "audit", "authenticator"] # brief: control-plane logs to CloudWatch

  depends_on = [aws_iam_role_policy_attachment.cluster] # the role needs its policy before EKS uses it
}

# ================= Node group (Section 2, check INF-06) =================
resource "aws_eks_node_group" "bedrock_nodes" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "bedrock-nodes"
  node_role_arn   = aws_iam_role.node.arn    # Part A node role
  subnet_ids      = aws_subnet.private[*].id # Section 2: private subnets
  instance_types  = ["t3.medium"]
  ami_type        = "AL2023_x86_64_STANDARD"

  scaling_config {
    min_size     = 2
    desired_size = 3
    max_size     = 3
  }

  depends_on = [aws_iam_role_policy_attachment.node] # nodes need their 3 policies to join
}

# ================= Add-ons (brief 2.2) =================
resource "aws_eks_addon" "this" {
  for_each = toset(["vpc-cni", "coredns", "kube-proxy", "eks-pod-identity-agent"])

  cluster_name                = aws_eks_cluster.main.name
  addon_name                  = each.key
  resolve_conflicts_on_create = "OVERWRITE" # take over EKS's default copies cleanly

  depends_on = [aws_eks_node_group.bedrock_nodes] # coredns needs nodes to run on
}

# ================= Pod Identity: LB Controller → bedrock-lbc (brief 2.2, check APP-02) =================
resource "aws_eks_pod_identity_association" "lbc" {
  cluster_name    = aws_eks_cluster.main.name
  namespace       = "kube-system"
  service_account = "aws-load-balancer-controller"
  role_arn        = aws_iam_role.lbc.arn # Part B role
}

# ================= Access entry: dev-view → View (brief Stage 5, checks DEV-04, DEV-05) =================
resource "aws_eks_access_entry" "dev_view" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_iam_user.dev_view.arn # Part C user
}

resource "aws_eks_access_policy_association" "dev_view" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_iam_user.dev_view.arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"

  access_scope {
    type = "cluster" # brief: "access scope type cluster"
  }

  depends_on = [aws_eks_access_entry.dev_view]
}

# ================= Access entry: GitHub Actions → Cluster admin (brief 6.1) =================
resource "aws_eks_access_entry" "github_actions" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_iam_role.github_actions.arn # Part D role
}

resource "aws_eks_access_policy_association" "github_actions" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_iam_role.github_actions.arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.github_actions]
}