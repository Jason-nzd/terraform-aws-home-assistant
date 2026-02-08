# Home Assistant on AWS Free Tier

This project deploys a private, secure, always‑on 'Home Assistant' instance using AWS free‑tier resources. 

'Home Assistant' is an open source home automation project: https://www.home-assistant.io

Once setup your private instance can be accessed remotely 24/7 via the web or using the official Android/iOS companion apps.

This Terraform setup includes:

- EC2 instance (t3.small) running Ubuntu 22.04
- Home Assistant via Docker
- Application Load Balancer (ALB) with HTTPS (self‑signed certificate)
- Public ALB website for remote access similiar to the format: `*.elb.amazonaws.com`

## Requirements

- Terraform v1.8 or newer
- AWS CLI configured with credentials
- An existing AWS EC2 key pair
- A `.pem` key pair file stored locally for SSH access

## Setup

### Clone the repository
```bash
git clone <your-repo-url>
cd <your-repo-folder>
```

### Edit the terraform.tfvars file with your values
```bash
key_pair_name = ""
local_private_key_path = ""
```

### Initialize and Validate Terraform
```bash
terraform init
terraform validate
```

### Apply the Terraform and wait 3-6 minutes for deployment
```bash
terraform plan
```

### Deployment Ready
A url similiar to `https://ha-alb-12345678.region.elb.amazonaws.com` will be output along with a quick ssh command to access the ec2 instance directly.

When accessing the website, the self-signed http certificate created by the ALB must be manually accepted on each device. This is a limitation of using the free ALB domain.

Home Assistant is now ready for testing.

### Shut Down Terraform
```bash
terraform destroy -auto-approve
```
Will wipe all resources and configurations created, putting your AWS back into a clean state.
