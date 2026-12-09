data "aws_caller_identity" "current" {}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "21.29.0"

  name               = "myapp-eks-cluster"
  kubernetes_version = "1.36"

  subnet_ids = module.myapp-vpc.private_subnets
  vpc_id     = module.myapp-vpc.vpc_id

  endpoint_public_access                   = true
  enable_cluster_creator_admin_permissions = false
  access_entries                           = {}

  endpoint_public_access_cidrs = [var.my_public_ip_cidr]

  create_iam_role = false

  iam_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/myapp-eks-cluster-service-role"

  addons = {
    coredns = {}
    eks-pod-identity-agent = {
      before_compute = true
    }
    kube-proxy = {}
    vpc-cni = {
      before_compute = true

      pod_identity_association = [{
        role_arn        = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/myapp-vpc-cni-pod-identity-role"
        service_account = "aws-node"
      }]

    }
  }

  eks_managed_node_groups = {
    dev = {
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = ["t3.small"]

      create_iam_role = false

      iam_role_arn = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/myapp-eks-node-role"

      min_size     = 1
      max_size     = 3
      desired_size = 3
    }
  }

  tags = {
    environment = "development"
    application = "myapp"
  }

  # Use EKS default envelope encryption
  create_kms_key           = false
  encryption_config        = null
  attach_encryption_policy = false

}
