FROM node:22-bookworm
RUN corepack enable
WORKDIR /app
COPY . .
# The web Vite config needs a secret-shaped value while it registers the
# noVNC proxy during the build. This is a public development placeholder only;
# production secrets arrive through Compose env_file at runtime and are not in
# the Docker build context.
ARG RAKAZO_BUILD_AUTH_SECRET=dev-secret-change-me-please-32chars
ENV NODE_ENV=development
ENV BETTER_AUTH_SECRET=${RAKAZO_BUILD_AUTH_SECRET}
RUN pnpm install --frozen-lockfile
RUN pnpm --filter @rakazo/web build
ENV NODE_ENV=production
ENV BETTER_AUTH_SECRET=
EXPOSE 3100 5173 7091
CMD ["pnpm", "--filter", "@rakazo/api", "start"]
