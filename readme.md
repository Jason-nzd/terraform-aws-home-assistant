# Home Assistant on AWS Free Tier

This project deploys a private, secure, always‑on 'Home Assistant' instance using AWS free‑tier resources. 

'Home Assistant' is an open source home automation project: https://www.home-assistant.io

This solution is designed to be combined with an old android phone running Tailscale or a similiar tunnelling VPN to link the AWS Home Assistant to your local LAN. If you have an old android phone this provides a basic Home Assistant solution at practically zero cost.

This Terraform setup includes:

- EC2 instance (t3.small) running Ubuntu 22.04
- Home Assistant via Docker
- Application Load Balancer (ALB) with HTTPS (self‑signed certificate)
- Public ALB website for remote access similiar to the format: `*.elb.amazonaws.com`

```mermaid
flowchart TD
    A[End User Device - Android/iPhone/Laptop/etc] --> B
    B[ALB Public Website *.elb.amazonaws.com] --> C{AWS Virtual Network}
    C --> D[EC2 Instance Running Home Assistant]
    C --> E[Tailscale VPN Tunnel] --> P
    P[Old Android Phone At Home 24/7] --> F{Home LAN}
    F --> G[Smart Lamps]
    F --> H[Smart Thermometers]
    F --> I[Security Cameras]
    F --> J[Other Home Devices]
```

## Requirements

- Terraform v1.8 or newer
- AWS CLI configured with credentials
- An existing AWS EC2 key pair
- A `.pem` key pair file stored locally for SSH access
- An old Android device or other LAN device running as a VPN endpoint

## Setup

### Clone the repository
```bash
git clone https://github.com/Jason-nzd/terraform-aws-home-assistant
cd terraform-aws-home-assistant
```

### Edit the terraform.tfvars file with your values
```bash
aws_region = "us-east-1"
ec2_instance_type = "t3.small"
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

Home Assistant is now ready for configuration.

### Shut Down Terraform
```bash
terraform destroy -auto-approve
```
Will wipe all resources and configurations created, putting your AWS back into a clean state.

## Todo:
- Integrate Tailscale VPN
- Provide security solutions