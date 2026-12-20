# Project Bedrock

This repo runs Google's Online Boutique (v0.10.7, 11 microservices) on Amazon EKS in us-east-1. Terraform builds the infrastructure, GitHub Actions builds and deploys the app, and Prometheus and Grafana watch it. The shopping cart is stored in ElastiCache Redis instead of the Redis pod that ships with the chart.

## Architecture

![Architecture](architecture.png)

Shoppers come in through the Application Load Balancer in the public subnets. The ALB sends traffic straight to the frontend pods, which run on three t3.medium nodes in the private subnets across us-east-1a and us-east-1b. The cart service keeps carts in ElastiCache Redis, also in the private subnets, and only traffic from inside the VPC can reach it on port 6379. The nodes have no public IPs, so they pull images and call AWS APIs through a single NAT gateway.

The ALB isn't created by Terraform. The AWS Load Balancer Controller builds it from `k8s/ingress.yaml`, and it gets its AWS permissions through EKS Pod Identity, so its service account has no IAM annotation.

Nothing in this repo holds an AWS key. GitHub Actions signs in through an OIDC role that only trusts this repository. The Redis endpoint lives in Secrets Manager and is passed to Helm when the app is deployed. A developer user, `bedrock-dev-view`, has read-only access to AWS and view-only access to the cluster.

What's where:

- `terraform/` holds the VPC, EKS, ECR, ElastiCache, Secrets Manager, IAM and budget
- `src/` and `helm-chart/` are copied from microservices-demo v0.10.7 (the chart is unmodified)
- `helm/values-eks.yaml` holds my overrides for the chart
- `k8s/ingress.yaml` is the Ingress that creates the ALB
- `monitoring/kps-values.yaml` holds the Grafana settings for kube-prometheus-stack
- `.github/workflows/` contains `terraform.yml` and `deploy.yml`
- `evidence/` has the emulator rehearsal output and the Grafana screenshot

## Prerequisites

- An AWS account, used as an IAM user (not root), with the AWS CLI v2 configured for us-east-1
- Terraform 1.11 or newer (I used 1.17)
- kubectl
- Helm 3. Windows blocked the unsigned helm.exe on my laptop, so I ran Helm from AWS CloudShell. The pipeline uses the Helm that's already on GitHub's runners.
- Docker Desktop for the emulator rehearsal (4 CPUs, 8 GB of memory)
- Git and a GitHub account

The state bucket is the only thing created by hand. I made it once with the CLI, with versioning and Block Public Access turned on:

```bash
aws s3api create-bucket --bucket bedrock-tfstate-altsoebar0260125 --region us-east-1
aws s3api put-bucket-versioning --bucket bedrock-tfstate-altsoebar0260125 \
  --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket bedrock-tfstate-altsoebar0260125 \
  --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
```

The budget email isn't in the repo. Locally it comes from `TF_VAR_budget_email`, and in the pipeline from the `BUDGET_EMAIL` secret. The variable is marked sensitive, so it doesn't show up in plans.

## Rehearsal on the AWS Emulator

Before spending any credits, I applied the full Terraform to the AWS Emulator running in Docker. I built the image from the Dockerfile in the brief and kept it outside the repo.

```bash
docker build -t aws-emulator .
MSYS_NO_PATHCONV=1 docker run --rm -d --name aws-emulator --memory=2g -p 127.0.0.1:9297:9297 \
  -e HOME="$HOME" -v "$HOME/.aws/emulator:$HOME/.aws/emulator" \
  aws-emulator -p 9297 --telemetry off
```

(`MSYS_NO_PATHCONV=1` is only needed in Git Bash on Windows. Without it, Git Bash rewrites the volume paths.)

Next, I pointed my shell at the emulator and checked I wasn't talking to my real account:

```bash
unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_PROFILE
export AWS_ENDPOINT_URL=https://127.0.0.1:9297
export AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
export AWS_CONFIG_FILE=~/.aws/emulator/9297/config
export AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem
export AWS_REGION=us-east-1 AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true
aws sts get-caller-identity     # account 000000000000
```

Terraform has a `use_emulator` switch. When it's true, `providers.tf` sends the ec2, eks, ecr, elasticache, iam, secretsmanager and sts calls to the emulator, and the budget is skipped (`count = 0`). A gitignored `terraform/emulator_override.tf` swaps the S3 backend for a local state file, so the rehearsal never touches the real state bucket.

```bash
cd terraform
export TF_DATA_DIR=.terraform-emulator
terraform init
terraform apply -auto-approve -var-file=emulator.tfvars -no-color | tee ../evidence/emulator-apply.txt
terraform plan -var-file=emulator.tfvars -no-color | tee ../evidence/emulator-replan.txt
```

The first run created 66 resources, and the second plan said "No changes.", so the code is idempotent. Both outputs are in `evidence/`. One thing I learned: don't set `port` on the ElastiCache cluster. The emulator picks a random port, and every plan then wants to change it.

## Deploy

**1. Infrastructure.** The first apply has to come from my laptop, because it creates the OIDC role the pipeline signs in with. I moved `emulator_override.tf` out of the folder first so Terraform used the S3 backend.

```bash
cd terraform
unset TF_DATA_DIR
export TF_VAR_budget_email=<my email>
terraform init
terraform plan -out=bedrock.tfplan
terraform apply bedrock.tfplan
aws eks update-kubeconfig --name project-bedrock-cluster --region us-east-1
kubectl get nodes    # 3 Ready
```

This creates 67 resources. After this first apply, Terraform changes go through the pipeline.

**2. Load Balancer Controller.** Chart version 3.7.1 matches the IAM policy in `terraform/policies/`. The deploy workflow also runs this, so a rebuilt cluster gets it automatically.

```bash
helm repo add eks https://aws.github.io/eks-charts
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller \
  -n kube-system --version 3.7.1 \
  --set clusterName=project-bedrock-cluster --set region=us-east-1 --set vpcId=<vpc_id> \
  --set serviceAccount.create=true --set serviceAccount.name=aws-load-balancer-controller
```

**3. The shop.** Run the deploy workflow (Actions, then deploy, then Run workflow). It builds the 11 images, pushes them to ECR tagged with the commit SHA, deploys the chart with the command from the brief, applies the Ingress and waits for `/_healthz` to return 200.

```bash
REDIS=$(aws secretsmanager get-secret-value --secret-id project-bedrock/cart-redis \
  --query SecretString --output text)
helm upgrade --install onlineboutique ./helm-chart \
  -n online-boutique --create-namespace \
  -f helm/values-eks.yaml \
  --set images.repository="$PREFIX" \
  --set images.tag="$TAG" \
  --set cartDatabase.connectionString="$REDIS" \
  --wait --timeout 10m
kubectl apply -f k8s/ingress.yaml
```

**4. Monitoring.**

```bash
helm upgrade --install kps oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
  -n monitoring --create-namespace -f monitoring/kps-values.yaml --wait --timeout 10m
kubectl port-forward -n monitoring svc/kps-grafana 3000:80
```

Grafana gets a 120-second liveness delay and a 512Mi memory limit. Without the delay, the probe kills Grafana during its first-start migrations. The screenshot in `evidence/` shows all 11 shop pods on the "Kubernetes / Compute Resources / Namespace (Pods)" dashboard.

**5. Read-only developer.** `bedrock-dev-view` has a console password and one access key. It has only the ReadOnlyAccess policy, plus an EKS access entry with AmazonEKSViewPolicy. It can list pods but can't create deployments, delete pods or read secrets, and `get-secret-value` returns AccessDenied.

## Pipeline

Both workflows sign in to AWS with `aws-actions/configure-aws-credentials` and `role-to-assume`, using `permissions: id-token: write`. There are no access keys stored in GitHub. The role's trust policy only accepts tokens from this repository.

**terraform.yml** runs when files in `terraform/` change.

- On a pull request it runs `fmt -check`, `validate` and `plan`, and then posts the plan as a PR comment starting with `### Terraform plan`.
- On a push to `main` it runs `terraform apply -auto-approve` in the `production` environment. That environment requires my approval, so nothing applies until I click Approve.

**deploy.yml** runs when `src/`, `helm/` or `k8s/` change, or by hand.

- The first job builds the 11 images in parallel with a matrix, for linux/amd64, and pushes them to ECR.
- The second job waits for all the builds. It installs or upgrades the Load Balancer Controller, reads the Redis endpoint from Secrets Manager, runs the Helm command, applies the Ingress and fails the run unless `/_healthz` returns 200.

Problems I hit and fixed along the way:

- The first deploy failed with "Not authorized to perform sts:AssumeRoleWithWebIdentity". GitHub now uses an immutable subject for new repos, `repo:<owner>@<owner-id>/<repo>@<repo-id>:...`, which didn't match `repo:Reetah123/project-bedrock:*`. The trust policy now accepts both forms, and both are still limited to this repo.
- The second deploy failed because Helm couldn't create the Services. Upgrading the controller chart generates a new webhook certificate, and for about 30 seconds the controller pods still served the old one, so the API server rejected the Services. Adding `--set keepTLSSecret=true` stopped the certificate from rotating on every run.
- The first PR plan showed a change to the budget, because my laptop and the GitHub secret had different emails. The plan also printed the address in a public comment. I made both emails the same and marked `budget_email` as sensitive.

## Teardown

Run these in order. If you skip step 1, the ALB and its security groups stay behind and block the VPC from being deleted.

1. Delete the Ingress, then wait until the ALB is gone from the EC2 console:
   ```bash
   kubectl delete -f k8s/ingress.yaml
   ```
2. Uninstall the Helm releases:
   ```bash
   helm uninstall kps -n monitoring
   helm uninstall onlineboutique -n online-boutique
   helm uninstall aws-load-balancer-controller -n kube-system
   ```
3. Destroy the infrastructure:
   ```bash
   cd terraform
   terraform destroy
   ```
4. Delete the access key of `bedrock-dev-view` if Terraform didn't, then empty and delete the state bucket:
   ```bash
   aws iam list-access-keys --user-name bedrock-dev-view
   aws s3 rm s3://bedrock-tfstate-altsoebar0260125 --recursive
   aws s3api delete-bucket --bucket bedrock-tfstate-altsoebar0260125
   ```
   Versioning is on, so the old object versions must be deleted before the bucket can be removed (the S3 console's Empty button does this).

Steps 1 to 3 are for the end of each work session. All four happen only after the grade is published.

## Bonus

### BON-03: Self-healing

I broke the shop twice on purpose and timed how long it took to come back on its own. While I did this, a loop on my laptop hit `/_healthz` through the ALB every 5 seconds (`evidence/bon03-healthz.log`). The pod and node lists from before and after are in `evidence/bon03-before.txt` and `evidence/bon03-after.txt`.

**1. Deleting the frontend pod**

```bash
kubectl delete pod -n online-boutique -l app=frontend
```

The Deployment saw it had 0 of 1 frontend pods and started a new one straight away (`frontend-69cf89cc5d-cd2pp` was replaced by `frontend-69cf89cc5d-qcttr`). The health log shows one check with no answer, then a 503 while the ALB had no healthy target, then 200 again. **The shop was down for about 16 to 21 seconds.** There's only one frontend replica, so a short gap is expected. Running two replicas would remove it.

**2. Terminating a worker node**

I terminated the node the frontend was running on, `ip-10-0-11-171` (`i-0cfce68ed919dddda`), from the EC2 API. Times below are from AWS and Kubernetes (UTC):

| Time | Event |
|---|---|
| 16:33:11 | Instance terminated |
| 16:33:12 | Kubernetes created replacement pods for frontend, paymentservice and shippingservice on the two surviving nodes |
| 16:33:24 | New frontend pod Ready, so the shop was serving again |
| 16:33:58 | The node group's Auto Scaling group launched a replacement instance, `i-05a09d667f08f0602` |
| 16:34:31 | The new node `ip-10-0-11-177` joined and was Ready, so we were back to 3 nodes |

**The shop was back in about 15 to 30 seconds** (the new pod was Ready after 13 seconds, plus the time for the ALB to mark it healthy). **The cluster was back to full size in under 1.5 minutes.** All 11 deployments stayed at 1/1 after the moves, and the ALB address didn't change.

Two layers repair themselves here. The Deployment keeps the right number of pods, and the managed node group (an Auto Scaling group with desired = 3) keeps the right number of nodes. The other two nodes had enough spare CPU and memory to take the moved pods while the replacement booted.
