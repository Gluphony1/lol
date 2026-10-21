FROM node:22-bookworm-slim

WORKDIR /app

# The web uses Node; the local music service uses Python with yt-dlp.
RUN apt-get update \
    && apt-get install -y --no-install-recommends python3 python3-venv ca-certificates \
    && rm -rf /var/lib/apt/lists/*

COPY package.json package-lock.json ./
RUN npm ci

COPY local-backend/requirements.txt ./local-backend/requirements.txt
RUN python3 -m venv /opt/luma-venv \
    && /opt/luma-venv/bin/pip install --no-cache-dir -r local-backend/requirements.txt

COPY . .

ENV NODE_ENV=development \
    LUMA_PYTHON=/opt/luma-venv/bin/python \
    LUMA_BIND_HOST=0.0.0.0 \
    LUMA_PUBLIC_ORIGIN=http://localhost:8787 \
    LUMA_PROFILE_PATH=/data/luma-profile.json

EXPOSE 8787 8765

CMD ["npm", "run", "local"]
