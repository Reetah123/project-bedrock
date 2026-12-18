resource "aws_secretsmanager_secret" "cart_redis" {
  name = "project-bedrock/cart-redis"

  # I would delete immediately on destroy, so next apply can reuse the same name.
  recovery_window_in_days = 0
}

# The secret's value: "<redis endpoint>:6379", taken from the cluster (brief 2.2)
resource "aws_secretsmanager_secret_version" "cart_redis" {
  secret_id     = aws_secretsmanager_secret.cart_redis.id
  secret_string = "${aws_elasticache_cluster.redis.cache_nodes[0].address}:6379"
}