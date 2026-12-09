variable "enable_eks_access" {
  description = "Create administrator access after the EKS cluster exists"
  type        = bool
  default     = false
}

resource "aws_eks_access_entry" "admin" {
  count = var.enable_eks_access ? 1 : 0

  cluster_name  = "myapp-eks-cluster"
  principal_arn = aws_iam_role.eks_admin.arn
  type          = "STANDARD"
}

resource "aws_eks_access_policy_association" "admin" {
  count = var.enable_eks_access ? 1 : 0

  cluster_name  = "myapp-eks-cluster"
  principal_arn = aws_iam_role.eks_admin.arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }

  depends_on = [aws_eks_access_entry.admin]
}