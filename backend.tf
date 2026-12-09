terraform {
  backend "s3" {
    bucket       = "johnpaul790-eks-tfstate"
    key          = "eks/terraform.tfstate"
    region       = "eu-central-1"
    encrypt      = true
    use_lockfile = true
  }
}
