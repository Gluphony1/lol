import http from "node:http";
import net from "node:net";

const listenPort = Number(process.env.LUMA_PROXY_PORT || 8787);
const targetPort = Number(process.env.LUMA_WEB_PORT || 8788);
const listenHost = process.env.LUMA_PROXY_HOST || "127.0.0.1";

const server = http.createServer((request, response) => {
  const upstream = http.request({
    hostname: "::1",
    port: targetPort,
    method: request.method,
    path: request.url,
    headers: request.headers,
  }, (upstreamResponse) => {
    response.writeHead(upstreamResponse.statusCode || 502, upstreamResponse.headers);
    upstreamResponse.pipe(response);
  });

  upstream.on("error", (error) => {
    if (!response.headersSent) response.writeHead(502, { "content-type": "text/plain; charset=utf-8" });
    response.end(`Luma web todavía está iniciando: ${error.message}`);
  });
  request.pipe(upstream);
});

server.on("upgrade", (request, socket, head) => {
  const upstream = net.connect(targetPort, "::1", () => {
    const lines = [`${request.method} ${request.url} HTTP/${request.httpVersion}`];
    for (let index = 0; index < request.rawHeaders.length; index += 2) {
      lines.push(`${request.rawHeaders[index]}: ${request.rawHeaders[index + 1]}`);
    }
    upstream.write(`${lines.join("\r\n")}\r\n\r\n`);
    if (head.length) upstream.write(head);
    socket.pipe(upstream).pipe(socket);
  });
  upstream.on("error", () => socket.destroy());
});

server.listen(listenPort, listenHost, () => {
  console.log(`Luma IPv4 proxy: http://${listenHost}:${listenPort} -> http://localhost:${targetPort}`);
});
