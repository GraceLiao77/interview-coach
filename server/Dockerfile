FROM node:22-slim
WORKDIR /app/server
RUN apt-get update -y && apt-get install -y openssl
# 当前的 WORKDIR（/app/server），写 ./ 就行
COPY server/package.json server/package-lock.json ./
RUN npm ci
#  Docker 会缓存每一步（layer），如果某一步的输入没变，就直接用上次的结果。
# 下次运行的时候这里之前都用缓存，build快很多
COPY server/ ./
COPY shared/ ../shared
RUN npx prisma generate
EXPOSE 3009
# CMD 的数组：每个词一个字符串
CMD [ "npx", "tsx", "src/index.ts" ]