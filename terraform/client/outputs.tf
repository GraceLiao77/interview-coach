# 3. outputs.tf：执行完后打印什么

# - 输出 bucket 的名字，后面上传文件时要用

output "bucket_name" {
  value = aws_s3_bucket.client_bucket.bucket
}

output "cloudfront_distribution_domain_name" {
  value = aws_cloudfront_distribution.client_distribution.domain_name
}

output "distribution_id" {
  value = aws_cloudfront_distribution.client_distribution.id
}