locals {
  azs           = ["us-east-1a", "us-east-1b"] # Section 2: two AZs
  public_cidrs  = ["10.0.1.0/24", "10.0.2.0/24"]
  private_cidrs = ["10.0.11.0/24", "10.0.12.0/24"]
}

# The VPC 
resource "aws_vpc" "main" {
  cidr_block           = "10.0.0.0/16"
  enable_dns_support   = true # VPC DNS resolver on
  enable_dns_hostnames = true # instances get DNS names; EKS nodes rely on this

  tags = {
    Name = "project-bedrock-vpc"
  }
}

# Internet gateway
resource "aws_internet_gateway" "main" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "project-bedrock-igw" }
}

# 2 public subnets 
resource "aws_subnet" "public" {
  count             = 2 # build two
  vpc_id            = aws_vpc.main.id
  cidr_block        = local.public_cidrs[count.index]
  availability_zone = local.azs[count.index]

  tags = {
    Name                     = "project-bedrock-public-${local.azs[count.index]}"
    "kubernetes.io/role/elb" = "1" # LB Controller: internet-facing ALBs go here
  }
}

# 2 private subnets 
resource "aws_subnet" "private" {
  count             = 2
  vpc_id            = aws_vpc.main.id
  cidr_block        = local.private_cidrs[count.index]
  availability_zone = local.azs[count.index]

  tags = {
    Name                              = "project-bedrock-private-${local.azs[count.index]}"
    "kubernetes.io/role/internal-elb" = "1" # LB Controller: internal LBs go here
  }
}

# Elastic IP for the NAT: a fixed public IP (step 2.2)
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "project-bedrock-nat-eip" }
}

# Exactly ONE NAT gateway, in the first public subnet 
resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id # [0] = the us-east-1a public subnet
  tags          = { Name = "project-bedrock-nat" }

  depends_on = [aws_internet_gateway.main] # the NAT needs the IGW to work
}

# Public route table: default route to the internet gateway
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.main.id
  }
  tags = { Name = "project-bedrock-public-rt" }
}

# Private route table: default route to the NAT gateway
resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id
  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }
  tags = { Name = "project-bedrock-private-rt" }
}

# Attach each subnet to its route table
resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private.id
}
