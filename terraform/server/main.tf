resource "aws_ecr_repository" "server_repository" {
  name                 = "interview-coach-server"
# tags are git commit hashes, so an old image can never be overwritten
  image_tag_mutability = "IMMUTABLE" # Prevents overwriting existing image tags
#    选 true：terraform destroy 时会连同镜像一起删除。镜像随时可以从 git 重新 build。
#    - 选 false：更安全，destroy 之前要先手动删掉镜像。
  force_delete         = true     

  image_scanning_configuration {
    scan_on_push = true # Automatically scans images for vulnerabilities on push
  }
}

