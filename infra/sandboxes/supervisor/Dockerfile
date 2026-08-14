FROM node:22-bookworm-slim
RUN corepack enable
WORKDIR /app
# Build from the repository root so workspace:* dependencies resolve through
# the pinned pnpm lockfile. The root .dockerignore excludes .env and runtime
# data from this context.
COPY . .
RUN pnpm install --frozen-lockfile
ENV NODE_ENV=production
CMD ["pnpm", "--filter", "@rakazo/sandbox-supervisor", "start"]
