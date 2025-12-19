#!/usr/bin/env bash
set -e

echo "==================================="
echo "Spike AI Builder - Deploy Script"
echo "==================================="

# Load .env if present
if [ -f .env ]; then
  export $(grep -v '^#' .env | xargs)
fi

# Check Node.js
echo "Checking Node.js version..."
node --version

# Install dependencies
echo "Installing dependencies..."
npm install --omit=dev

# Check credentials
if [ ! -f "credentials.json" ]; then
  echo "ERROR: credentials.json not found at project root!"
  exit 1
else
  echo "credentials.json found ✓"
fi

# API key warning
if [ -z "$LITELLM_API_KEY" ]; then
  echo "WARNING: LITELLM_API_KEY not set"
fi

# ---- PORT SELECTION LOGIC ----
PRIMARY_PORT=8000
FALLBACK_PORT=3000

echo "Attempting to start server on port ${PRIMARY_PORT}..."

export PORT=${PRIMARY_PORT}
export HOST=127.0.0.1

npx tsx server/index.ts &
SERVER_PID=$!
sleep 3

health_check () {
  curl -s http://127.0.0.1:$1/health > /dev/null 2>&1
}

ATTEMPTS=0
MAX_ATTEMPTS=5

until health_check ${PRIMARY_PORT}; do
  ATTEMPTS=$((ATTEMPTS+1))
  if [ "$ATTEMPTS" -ge "$MAX_ATTEMPTS" ]; then
    echo "Port ${PRIMARY_PORT} failed. Falling back to ${FALLBACK_PORT}..."
    kill $SERVER_PID
    wait $SERVER_PID 2>/dev/null || true
    break
  fi
  sleep 1
done

# ---- FALLBACK TO 3000 ----
if ! health_check ${PRIMARY_PORT}; then
  export PORT=${FALLBACK_PORT}
  echo "Starting server on fallback port ${FALLBACK_PORT}..."
  npx tsx server/index.ts &
  SERVER_PID=$!
  sleep 3

  ATTEMPTS=0
  until health_check ${FALLBACK_PORT}; do
    ATTEMPTS=$((ATTEMPTS+1))
    if [ "$ATTEMPTS" -ge "$MAX_ATTEMPTS" ]; then
      echo "ERROR: Server failed to start on both ports"
      kill $SERVER_PID
      exit 1
    fi
    sleep 1
  done

  ACTIVE_PORT=${FALLBACK_PORT}
else
  ACTIVE_PORT=${PRIMARY_PORT}
fi

echo "✓ Server is healthy on port ${ACTIVE_PORT}"
echo "==================================="
echo "Deployment complete!"
echo "Server running on port ${ACTIVE_PORT}"
echo "API endpoint: POST http://127.0.0.1:${ACTIVE_PORT}/query"
echo "==================================="

wait $SERVER_PID
