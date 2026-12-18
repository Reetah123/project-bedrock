resource "aws_elasticache_subnet_group" "cache" {
  name       = "bedrock-cache-subnets"
  subnet_ids = aws_subnet.private[*].id # [*] = "the id of every private subnet"
}

# Firewall for the cache: 6379 from inside the VPC only (brief 2.2, check DAT-03)
resource "aws_security_group" "cache" {
  name        = "bedrock-cache-sg"
  description = "Redis 6379 from inside the VPC only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "Redis from the VPC"
    from_port   = 6379
    to_port     = 6379
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }
}

# The Redis cache itself (brief 2.2)
resource "aws_elasticache_cluster" "redis" {
  cluster_id         = "bedrock-cart-redis"
  engine             = "redis"
  node_type          = "cache.t4g.micro"
  num_cache_nodes    = 1
  subnet_group_name  = aws_elasticache_subnet_group.cache.name
  security_group_ids = [aws_security_group.cache.id]

  transit_encryption_enabled = false # brief: the cart only speaks plain Redis
}