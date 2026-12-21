const json = (value, status = 200) =>
  new Response(JSON.stringify(value), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
  });

function randomHex(bytes = 24) {
  const data = crypto.getRandomValues(new Uint8Array(bytes));
  return [...data].map((v) => v.toString(16).padStart(2, "0")).join("");
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (request.method === "GET" && url.pathname === "/health") {
      return json({ ok: true, service: "alpinetrack-relay", version: 1 });
    }
    if (request.method === "POST" && url.pathname === "/v1/rooms") {
      const roomId = randomHex(16);
      const token = randomHex(32);
      const stub = env.ROOMS.get(env.ROOMS.idFromName(roomId));
      const init = await stub.fetch("https://room.internal/init", {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({ token, expiresAt: Date.now() + 180 * 24 * 60 * 60 * 1000 }),
      });
      if (!init.ok) return json({ error: "room_init_failed" }, 503);
      return json({ roomId, token, websocket: `wss://${url.host}/v1/rooms/${roomId}?token=${token}` }, 201);
    }
    const match = url.pathname.match(/^\/v1\/rooms\/([a-f0-9]{32})$/);
    if (match && request.headers.get("Upgrade")?.toLowerCase() === "websocket") {
      const stub = env.ROOMS.get(env.ROOMS.idFromName(match[1]));
      const internalUrl = new URL("https://room.internal/connect");
      internalUrl.search = url.search;
      return stub.fetch(new Request(internalUrl, request));
    }
    return json({ error: "not_found" }, 404);
  },
};

export class FriendRoom {
  constructor(state) {
    this.state = state;
    this.sockets = new Set();
    this.state.setWebSocketAutoResponse(new WebSocketRequestResponsePair("ping", "pong"));
  }

  async fetch(request) {
    const url = new URL(request.url);
    if (request.method === "POST" && url.pathname === "/init") {
      const body = await request.json();
      if (typeof body.token !== "string" || !/^[a-f0-9]{64}$/.test(body.token)) {
        return new Response("bad token", { status: 400 });
      }
      const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(body.token));
      await this.state.storage.put("tokenHash", [...new Uint8Array(digest)].map(v => v.toString(16).padStart(2, "0")).join(""));
      await this.state.storage.put("expiresAt", body.expiresAt);
      await this.state.storage.setAlarm(body.expiresAt);
      return new Response("ok");
    }
    if (request.method === "GET" && url.pathname === "/connect") {
      if (await this.state.storage.get("expiresAt") < Date.now()) {
        return new Response("expired", { status: 410 });
      }
      const token = url.searchParams.get("token") || "";
      const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(token));
      const supplied = [...new Uint8Array(digest)].map(v => v.toString(16).padStart(2, "0")).join("");
      const expected = await this.state.storage.get("tokenHash");
      if (!expected || supplied !== expected) return new Response("unauthorized", { status: 401 });
      if (this.state.getWebSockets().length >= 2) return new Response("room_full", { status: 409 });
      const pair = new WebSocketPair();
      const [client, server] = Object.values(pair);
      this.state.acceptWebSocket(server);
      server.serializeAttachment({ connectedAt: Date.now() });
      return new Response(null, { status: 101, webSocket: client });
    }
    return new Response("not found", { status: 404 });
  }

  async webSocketMessage(socket, message) {
    if (typeof message !== "string" || message.length > 4096) {
      socket.close(1009, "message too large");
      return;
    }
    // Opaque end-to-end encrypted payloads only. No location parsing or storage.
    for (const peer of this.state.getWebSockets()) {
      if (peer !== socket && peer.readyState === WebSocket.OPEN) {
        try { peer.send(message); } catch { /* peer is disconnecting */ }
      }
    }
  }

  async webSocketClose(socket) {
    try { socket.close(1000, "peer disconnected"); } catch { /* already closed */ }
  }

  async webSocketError(socket) {
    try { socket.close(1011, "relay error"); } catch { /* already closed */ }
  }

  async alarm() {
    for (const socket of this.state.getWebSockets()) {
      try { socket.close(1001, "room expired"); } catch { /* already closed */ }
    }
    await this.state.storage.deleteAll();
  }
}
