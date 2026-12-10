# AWS EKS Infrastructure Automation with Terraform and GitHub Actions

[![EKS Terraform CI/CD](https://github.com/Johnpaul790/terraform-aws-eks-kubernetes-nginx/actions/workflows/terraform-eks.yml/badge.svg?branch=main)](https://github.com/Johnpaul790/terraform-aws-eks-kubernetes-nginx/actions/workflows/terraform-eks.yml)

**AWS | Terraform | GitHub Actions | OIDC | Amazon EKS | Kubernetes | Helm | EKS Pod Identity | NGINX**

## Overview

This project demonstrates a security-conscious DevOps workflow for provisioning AWS infrastructure and deploying a containerized NGINX application on Amazon Elastic Kubernetes Service (EKS). Terraform manages networking, the EKS cluster, managed worker nodes and IAM resources. GitHub Actions validates the Terraform configurations on pushes to `main` and provides an explicitly triggered infrastructure plan/apply workflow using OpenID Connect (OIDC) authentication to AWS.

The application runs in private subnets and is exposed through an internet-facing AWS Network Load Balancer (NLB) with direct Pod IP targets. The AWS Load Balancer Controller and the VPC CNI use dedicated IAM roles through **EKS Pod Identity**, independently of the GitHub Actions deployment identity.

Infrastructure deployment, Kubernetes administration and application delivery are deliberately separated.

## Key outcomes

- Provisioned an EKS cluster with Kubernetes `1.36`, a three-node managed node group and a VPC spanning three Availability Zones.
- Implemented two Terraform roots with separate encrypted S3 state objects and native S3 state locking.
- Configured GitHub Actions OIDC federation to AWS without storing long-lived AWS access keys in the workflow.
- Implemented push-triggered Terraform formatting and validation, plus manually controlled infrastructure planning and application.
- Restricted the public Kubernetes API endpoint to the administrator's IPv4 `/32` and required MFA to assume the Kubernetes administrator IAM role.
- Configured EKS Pod Identity for the VPC CNI and AWS Load Balancer Controller using dedicated IAM roles with workload-specific trust conditions.
- Installed AWS Load Balancer Controller `v3.7.1` with Helm and deployed two NGINX `1.30.6` replicas with health probes and resource controls.
- Verified both NGINX targets as healthy and confirmed external HTTP `200 OK` through the NLB.

## Architecture

```mermaid
flowchart TB
    Dev["Developer / Git push"] --> CI["GitHub Actions: format and validate both roots"]
    Dev --> Manual["Manual workflow dispatch: plan or apply"]
    Manual --> OIDC["GitHub OIDC / AWS STS"]
    OIDC --> Deploy["GitHubActionsEKSDeployRole"]
    Deploy --> TF["Terraform: main root"]
    TF --> State["Encrypted S3 state / native lockfiles"]
    TF --> API["Amazon EKS control plane"]
    TF --> VPC
    Admin["Local administrator"] --> Boot["Terraform: bootstrap root"]
    Boot --> State
    Boot --> Roles["Service roles / EKS access / Pod Identity associations"]
    Admin --> MFA["MFA / EKSAdminRole"]
    MFA -->|"Restricted public API"| API
    API -.-> Nodes

    subgraph VPC["AWS VPC: eu-central-1 / three AZs"]
        subgraph Public["Public subnets"]
            NLB["Internet-facing NLB: TCP 80"]
            NAT["Single NAT Gateway"]
        end
        subgraph Private["Private subnets"]
            Nodes["3 managed EC2 worker nodes"]
            CNI["VPC CNI / aws-node"]
            LBC["AWS Load Balancer Controller"]
            P1["NGINX Pod 1:80"]
            P2["NGINX Pod 2:80"]
        end
        Nodes -.-> NAT
        Nodes -.-> P1
        Nodes -.-> P2
        LBC -.->|"Reconciles Service"| NLB
        NLB -->|"IP target"| P1
        NLB -->|"IP target"| P2
    end
    Roles -.->|"EKS Pod Identity"| CNI
    Roles -.->|"EKS Pod Identity"| LBC
    Internet["Internet client"] -->|"HTTP :80"| NLB
```

The diagram distinguishes three paths: infrastructure automation through GitHub Actions, administrator access through MFA, and application traffic through the NLB. The NAT Gateway provides outbound connectivity for private resources; it is not on the inbound HTTP traffic path. The controller configures AWS load-balancing resources but does not proxy application requests.

## Technology stack

| Component | Implementation |
| --- | --- |
| AWS region | `eu-central-1` (Frankfurt) |
| Terraform | `1.16.2` in GitHub Actions; AWS provider `~> 6.0` |
| Terraform modules | EKS `21.29.0`, VPC `6.7.3` |
| State management | S3, encrypted state, separate root state keys, `use_lockfile = true` |
| CI/CD | GitHub Actions, manual Terraform plan/apply, OIDC to AWS STS |
| Kubernetes | Amazon EKS `1.36`, cluster `myapp-eks-cluster` |
| Compute | Managed node group `dev`, `t3.small`, Amazon Linux 2023 x86_64 |
| Networking | VPC, six subnets across three AZs, internet gateway, single NAT Gateway |
| Workload identity | EKS Pod Identity for VPC CNI and AWS Load Balancer Controller |
| Application delivery | Helm for controller; `kubectl` for NGINX |
| Application | `nginx:1.30.6`, two replicas |
| Load balancing | AWS Load Balancer Controller `v3.7.1`; internet-facing NLB, IP targets |

## Repository structure

```text
.
├── .github/workflows/
│   ├── terraform-eks.yml                    # CI and manual infrastructure deployment
│   └── test-oidc.yml                        # Standalone AWS authentication test
├── bootstrap/
│   ├── backend.tf                           # Separate S3 state and AWS provider
│   ├── service-roles.tf                     # EKS cluster, node and VPC CNI roles
│   ├── eks-admin-role.tf                    # MFA-protected administrator role
│   ├── access.tf                            # EKS access entry and policy association
│   ├── load-balancer-controller.tf          # IAM role, policy and Pod Identity association
│   ├── aws-load-balancer-controller-policy.json
│   └── .terraform.lock.hcl
├── iam/
│   ├── github-eks-trust.json                 # GitHub OIDC trust policy
│   ├── eks-deployment-policy.json            # AWS infrastructure deployment permissions
│   └── terraform-state-policy.json           # Main state and lockfile permissions
├── backend.tf                               # Main infrastructure S3 backend
├── eks-cluster.tf                           # EKS cluster, add-ons and node group
├── vpc.tf                                   # Networking and subnet discovery tags
├── providers.tf                             # Provider requirements
├── variable.tf                              # Administrator CIDR input
├── eks-vpc-network.auto.tfvars               # Non-secret network settings
├── terraform.tfvars.example                  # Example variable file
├── nginx-config.yaml                         # Deployment and LoadBalancer Service
├── .terraform.lock.hcl
├── .gitignore
├── pictures/
└── README.md
```

## Infrastructure and security design

### Networking and Kubernetes

| Setting | Configuration |
| --- | --- |
| VPC CIDR | `10.0.0.0/16` |
| Private subnets | `10.0.1.0/24`, `10.0.2.0/24`, `10.0.3.0/24` |
| Public subnets | `10.0.4.0/24`, `10.0.5.0/24`, `10.0.6.0/24` |
| Node group capacity (min / desired / max) | `1 / 3 / 3` |
| EKS public API | Enabled; restricted to `my_public_ip_cidr` |
| EKS cluster creator admin | Disabled |
| EKS add-ons | CoreDNS, kube-proxy, VPC CNI, EKS Pod Identity Agent |
| Subnet discovery | Public `kubernetes.io/role/elb`; private `kubernetes.io/role/internal-elb` |

### Separate Terraform roots

Both roots use the same S3 bucket, with separate state objects:

| Root | State key | Responsibility |
| --- | --- | --- |
| Repository root | `eks/terraform.tfstate` | VPC, EKS, managed nodes, add-ons |
| `bootstrap/` | `bootstrap/terraform.tfstate` | IAM service roles, administrator access and controller identity |

The `bootstrap/` root is applied by an authorized local AWS administrator. Cluster-dependent resources are enabled with `enable_eks_access=true` only after the EKS cluster exists. The repository's deployment-role state policy grants access to the main infrastructure state and lockfile, not the bootstrap state.

### Identity and access management

| Identity | Authentication / authorization | Responsibility |
| --- | --- | --- |
| `GitHubActionsEKSDeployRole` | GitHub OIDC, `sts:AssumeRoleWithWebIdentity`; trust bound to repository and `eks-lab` environment | Terraform main-root infrastructure operations |
| `EKSAdminRole` | MFA-required `sts:AssumeRole`; EKS access entry with `AmazonEKSClusterAdminPolicy` | Kubernetes administration |
| `myapp-eks-cluster-service-role` | Trusted by `eks.amazonaws.com` | EKS control plane |
| `myapp-eks-node-role` | Trusted by `ec2.amazonaws.com` | Managed worker nodes; ECR image pulls |
| `myapp-vpc-cni-pod-identity-role` | EKS Pod Identity; `kube-system/aws-node` | VPC CNI networking |
| `myapp-load-balancer-controller-role` | EKS Pod Identity; `kube-system/aws-load-balancer-controller` | ELB and related networking resources |

The workload trust policies require matching cluster ARN, namespace and ServiceAccount session tags. The controller's version-matched upstream IAM policy is stored in `bootstrap/aws-load-balancer-controller-policy.json` and managed through Terraform. GitHub OIDC and EKS Pod Identity serve different purposes: the former authenticates the CI/CD runner; the latter provides temporary AWS credentials to Kubernetes workloads. The controller does not use IRSA or require a ServiceAccount role annotation.

The deployment role uses explicit permission statements for the project EKS resources, regional networking, service-role passing, state access and required supporting operations. Some networking and discovery actions have broader resource scopes where needed; the role is not a general-purpose IAM administrator. A clean deployment into another account or with a replacement launch template requires reviewing the account-specific policies and trust configuration.

## GitHub Actions CI/CD

The main workflow is [`.github/workflows/terraform-eks.yml`](.github/workflows/terraform-eks.yml).

```mermaid
flowchart LR
    Push["Push to main"] --> Validate["Format / init without backend / validate both roots"]
    Dispatch["Manual dispatch on main"] --> Validate
    Validate --> Gate{"Manual dispatch?"}
    Gate -->|"No"| End["CI complete"]
    Gate -->|"Yes"| Auth["Assume AWS role with OIDC"]
    Auth --> Plan["Init S3 backend / plan / show saved plan"]
    Plan --> Choice{"Operation"}
    Choice -->|"plan"| End
    Choice -->|"apply"| Confirm{"confirm_apply = APPLY?"}
    Confirm -->|"Yes"| Apply["Apply exact saved plan"]
    Confirm -->|"No"| Stop["Refuse apply"]
```

| Trigger | Behavior |
| --- | --- |
| Push to `main` | Run recursive `terraform fmt -check`; initialize both roots with `-backend=false`; validate both configurations. No infrastructure changes. |
| Manual dispatch: `plan` | Validate both roots, assume the AWS role through OIDC, initialize the main remote backend and generate/show a saved Terraform plan. |
| Manual dispatch: `apply` | Same as plan, followed by application of the exact saved plan only when `confirm_apply` equals `APPLY`. |

The deployment job runs only on manual dispatch from `main`, uses the `eks-lab` GitHub environment and serializes runs through the `eks-terraform-state` concurrency group without canceling an in-progress deployment. AWS account selection is checked by the credentials action, and the runner's identity is verified using `aws sts get-caller-identity`. State locking adds another layer of coordination for infrastructure changes.

The separate [`test-oidc.yml`](.github/workflows/test-oidc.yml) workflow allows the AWS connection to be tested independently. The main workflow does not apply the bootstrap root or deploy Kubernetes manifests. It does not expose a destroy operation.

## Deployment guide

### Prerequisites and account preparation

- AWS CLI, Terraform, Git, `kubectl` and Helm installed locally.
- AWS credentials for an administrator authorized to configure IAM, the S3 backend and bootstrap resources. Configure the local MFA role profile `eks-admin` for Kubernetes administration.
- An existing S3 state bucket, with secure access controls; configure encryption, public access blocking and versioning as appropriate. The bucket itself is not created by these Terraform roots.
- A GitHub repository with Actions enabled and the `eks-lab` environment configured.
- A GitHub OIDC provider (`token.actions.githubusercontent.com`) in AWS and the deployment role, with the trust and permission documents under `iam/` configured for the actual AWS account, repository, environment and OIDC subject.

The repository currently contains account-specific backend settings, role ARNs, OIDC subject and an approved EC2 launch-template ARN. Before reproducing this lab in a different account or recreating a launch template, adapt those values and verify the corresponding IAM policies. Do not copy the existing role trust into an unrelated repository. Keep state, plans, credentials and administrator-specific variable values out of Git.

### 1. Clone the repository and prepare bootstrap resources

```bash
git clone https://github.com/Johnpaul790/terraform-aws-eks-kubernetes-nginx.git
cd terraform-aws-eks-kubernetes-nginx

# Use the authorized local AWS administrator identity.
terraform -chdir=bootstrap init
terraform -chdir=bootstrap plan -var='enable_eks_access=false'
terraform -chdir=bootstrap apply -var='enable_eks_access=false'
```

Use `false` for a new cluster deployment only. If the cluster already exists with active access entries and associations, retain `true` to avoid removing them inadvertently. Review every plan before applying.

### 2. Provision the main infrastructure through GitHub Actions

Obtain the current public IPv4 address from the administrator's machine:

```bash
curl -4 https://checkip.amazonaws.com
```

Open **Actions > EKS Terraform CI/CD > Run workflow** on `main`.

| Input | First run | Deployment run |
| --- | --- | --- |
| `operation` | `plan` | `apply` |
| `admin_cidr` | Your public IPv4 followed by `/32` | Same CIDR |
| `confirm_apply` | Leave empty | `APPLY` |

Review the plan output before requesting an apply. The apply workflow generates its own fresh plan and applies that saved plan. Non-secret networking values are already defined in `eks-vpc-network.auto.tfvars`; the administrator CIDR is supplied at runtime by the workflow.

### 3. Enable cluster administration and controller Pod Identity

After the cluster exists, use the authorized local AWS administrator to enable cluster-dependent bootstrap resources:

```bash
terraform -chdir=bootstrap plan -var='enable_eks_access=true'
terraform -chdir=bootstrap apply -var='enable_eks_access=true'
```

The bootstrap root manages the EKS administrator access entry, cluster-wide access policy association, controller IAM policy, dedicated role, policy attachment and Pod Identity association. The controller ServiceAccount will be created during the Helm installation. The existing VPC CNI Pod Identity is configured in the main root's EKS add-on configuration.

### 4. Connect to EKS

Use an AWS identity with `eks:DescribeCluster` to generate kubeconfig. Then use the MFA-enabled `eks-admin` profile for Kubernetes operations (ensure the kubeconfig exec configuration uses that profile, not a different fixed profile).

```bash
aws eks update-kubeconfig \
  --region eu-central-1 --name myapp-eks-cluster

AWS_PROFILE=eks-admin kubectl get nodes
AWS_PROFILE=eks-admin kubectl get pods -n kube-system
```

### 5. Install the AWS Load Balancer Controller

```bash
helm repo add eks https://aws.github.io/eks-charts
helm repo update eks

VPC_ID=$(aws eks describe-cluster \
  --name myapp-eks-cluster \
  --region eu-central-1 \
  --query 'cluster.resourcesVpcConfig.vpcId' \
  --output text) && \
AWS_PROFILE=eks-admin helm install aws-load-balancer-controller \
  eks/aws-load-balancer-controller \
  --namespace kube-system \
  --version 3.7.1 \
  --set clusterName=myapp-eks-cluster \
  --set region=eu-central-1 \
  --set vpcId="$VPC_ID" \
  --set serviceAccount.create=true \
  --set serviceAccount.name=aws-load-balancer-controller

AWS_PROFILE=eks-admin kubectl rollout status \
  deployment/aws-load-balancer-controller \
  -n kube-system --timeout=300s
```

The ServiceAccount name and namespace match the Pod Identity association created by Terraform. No `eksctl` IRSA creation or manual IAM policy creation is required. Installing the controller before creating the LoadBalancer Service also avoids the initial pending state observed during the lab.

### 6. Deploy NGINX and verify the application

```bash
AWS_PROFILE=eks-admin kubectl apply -f nginx-config.yaml
AWS_PROFILE=eks-admin kubectl rollout status deployment/nginx --timeout=180s
AWS_PROFILE=eks-admin kubectl get pods -l app=nginx -o wide
AWS_PROFILE=eks-admin kubectl get svc nginx -o wide
```

| Workload setting | Value |
| --- | --- |
| Replicas | `2` |
| Container image | `nginx:1.30.6` |
| Readiness and liveness probes | HTTP GET `/` on port `80` |
| CPU request / limit | `25m` / `200m` |
| Memory request / limit | `32Mi` / `128Mi` |
| Service type | `LoadBalancer` |
| Load balancer class | `service.k8s.aws/nlb` |
| NLB scheme / target type | `internet-facing` / `ip` |
| Service selector | `app: nginx` |

Once the external DNS hostname is assigned, test the endpoint:

```bash
NLB_DNS=$(AWS_PROFILE=eks-admin kubectl get svc nginx \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')

curl -i --max-time 20 "http://$NLB_DNS"
```

To verify target health, locate the TargetGroupBinding generated for NGINX, then use an AWS identity with Elastic Load Balancing read permissions:

```bash
AWS_PROFILE=eks-admin kubectl get targetgroupbindings

# Replace the value with the generated NGINX TargetGroupBinding name.
TGB_NAME="REPLACE_WITH_NGINX_TARGETGROUPBINDING_NAME"
TG_ARN=$(AWS_PROFILE=eks-admin kubectl get targetgroupbinding \
  "$TGB_NAME" \
  -o jsonpath='{.spec.targetGroupARN}')

aws elbv2 describe-target-health \
  --target-group-arn "$TG_ARN" \
  --region eu-central-1 \
  --query 'TargetHealthDescriptions[].{IP:Target.Id,Port:Target.Port,Health:TargetHealth.State}' \
  --output table
```

Set `TGB_NAME` to the actual resource name before executing the health check. The NLB forwards TCP connections directly to healthy Pod IPs rather than using worker nodes as targets.

## Deployment verification

The current GitHub Actions / Pod Identity implementation was verified on 9–10 December 2026. Results describe the tested lab run, not a permanent public service.

| Verification | Observed result |
| --- | --- |
| Bootstrap controller resources | `4 added, 0 changed, 0 destroyed` |
| Helm release | Controller `v3.7.1`, revision `1`, deployed; rollout successful |
| NGINX Pods | `2/2` ready, `Running`, zero restarts; placed on separate worker nodes |
| NLB | Internet-facing network load balancer, listener TCP `80`, direct IP targets |
| NLB target health | `2/2 healthy`, both Pod IPs on port `80` |
| External application | `HTTP/1.1 200 OK`; `Server: nginx/1.30.6` |
| GitHub Actions push run | #19, commit [`a078db3`](https://github.com/Johnpaul790/terraform-aws-eks-kubernetes-nginx/commit/a078db3), successful validation of both roots; 46 seconds |
| Final manual GitHub Actions plan | Successful AWS role assumption, state refresh and no changes to the main root; apply skipped |

Representative terminal results from this deployment:

```text
Apply complete! Resources: 4 added, 0 changed, 0 destroyed.
deployment "aws-load-balancer-controller" successfully rolled out
HTTP/1.1 200 OK
Server: nginx/1.30.6
```

```text
Health    IP           Port
healthy   10.0.3.112   80
healthy   10.0.1.233   80
```

Final CI/CD plan result:

```text
No changes. Your infrastructure matches the configuration.
```

### Troubleshooting and resolution

The NGINX application initially ran successfully inside the cluster while its LoadBalancer Service remained pending. The controller was not installed. The resolution was to provision its dedicated IAM policy and role with Terraform, establish the EKS Pod Identity association, and install the controller using Helm. A temporary webhook error during startup cleared on automatic reconciliation, after which the controller created the NLB and registered both Pod targets. No additional policy expansion was necessary for this controller setup.

Useful diagnostic commands:

```bash
AWS_PROFILE=eks-admin kubectl describe svc nginx
AWS_PROFILE=eks-admin kubectl logs -n kube-system \
  -l app.kubernetes.io/name=aws-load-balancer-controller --since=15m --tail=50
```

### Earlier deployment screenshots

The existing `pictures/` images below document the earlier IRSA-based version of this lab. They illustrate the NGINX and NLB architecture but are not evidence of the current OIDC/Pod Identity implementation. The current-run verification is recorded separately above.

- [Two running NGINX Pods](pictures/nginx-two-pods.png)
- [AWS Network Load Balancer](pictures/aws-network-load-balancer.png)
- [Healthy NGINX IP targets](pictures/nginx-healthy-targets.png)
- [NGINX welcome page](pictures/nginx-welcome.png)

## Design trade-offs and scope

- **Controlled infrastructure changes:** Git pushes perform validation only; AWS changes require manual workflow dispatch and explicit confirmation. Kubernetes deployment is currently performed separately through Helm and `kubectl`, not by the pipeline.
- **Identity separation:** OIDC for CI/CD, MFA for administrators and Pod Identity for workloads. The bootstrap root remains a privileged local operation.
- **Cost-conscious networking:** A single NAT Gateway reduces lab costs but is not a highly available multi-AZ NAT design.
- **Workload availability:** Two healthy replicas ran on separate nodes; placement across failure domains is not enforced by topology spread or anti-affinity. The node group has size limits but no autoscaler is installed by this configuration.
- **Development scope:** Public HTTP is used for the demo. TLS, centralized application monitoring, automated application delivery, and stronger production availability controls are outside the current scope.

## Infrastructure cleanup

EKS, EC2, NAT Gateway, NLB and public IPv4 resources incur ongoing AWS charges. Tear down the lab when it is no longer needed. Keep the controller and its permissions available until Kubernetes-managed AWS load-balancing resources have been removed.

### 1. Delete the application and verify NLB cleanup

```bash
AWS_PROFILE=eks-admin kubectl delete -f nginx-config.yaml
AWS_PROFILE=eks-admin kubectl get svc nginx
```

Confirm the NGINX Service is gone and the associated NLB and target group have been deleted. Check the AWS console or use the AWS CLI with an authorized account.

### 2. Remove the controller, then disable cluster-dependent bootstrap resources

```bash
AWS_PROFILE=eks-admin helm uninstall aws-load-balancer-controller -n kube-system

# Use the authorized local AWS administrator.
terraform -chdir=bootstrap plan -var='enable_eks_access=false'
terraform -chdir=bootstrap apply -var='enable_eks_access=false'
```

This removes the cluster-dependent administrator access and controller association before the cluster is destroyed, while preserving service roles required by the remaining infrastructure. Complete all required Kubernetes operations first.

### 3. Destroy the main infrastructure, then the remaining bootstrap resources

The current GitHub Actions workflow supports only `plan` and `apply`, not `destroy`. Use a suitably authorized local AWS identity and review the destruction plan. Supply the administrator CIDR used in the original deployment when prompted or via a variable.

```bash
terraform init
terraform plan -destroy -out=destroy.tfplan
terraform apply destroy.tfplan

terraform -chdir=bootstrap plan -destroy \
  -var='enable_eks_access=false' -out=destroy.tfplan
terraform -chdir=bootstrap apply destroy.tfplan
```

Verify the project EKS cluster, worker nodes, NLB, target group, NAT Gateway, Elastic IP and VPC resources are removed. Check both Terraform states for remaining managed resources. The pre-existing S3 state bucket, GitHub OIDC provider and deployment role are outside these Terraform roots; retain them for future runs or remove them separately only when no other workflow depends on them. Keep state available until cleanup is verified. Do not commit generated plan files.

## References

- [Amazon EKS](https://docs.aws.amazon.com/eks/)
- [EKS Pod Identity](https://docs.aws.amazon.com/eks/latest/userguide/pod-identities.html)
- [AWS Load Balancer Controller](https://kubernetes-sigs.github.io/aws-load-balancer-controller/)
- [GitHub Actions: configuring OIDC in AWS](https://docs.github.com/en/actions/security-for-github-actions/security-hardening-your-deployments/configuring-openid-connect-in-amazon-web-services)
- [Terraform S3 backend](https://developer.hashicorp.com/terraform/language/backend/s3)
- [Terraform AWS EKS module](https://github.com/terraform-aws-modules/terraform-aws-eks)
- [Terraform AWS VPC module](https://github.com/terraform-aws-modules/terraform-aws-vpc)
- [Kubernetes Deployments](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/)
- [Kubernetes Services](https://kubernetes.io/docs/concepts/services-networking/service/)
