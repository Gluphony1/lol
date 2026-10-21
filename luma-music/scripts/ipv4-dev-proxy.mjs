import http from "node:http";
import net from "node:net";

const listenPort = Number(process.env.LUMA_PROXY_PORT || 8787);
const targetPort = Number(process.env.LUMA_WEB_PORT || 8788);
const listenHost = process.env.LUMA_PROXY_HOST || "127.0.0.1";
// Vinext binds its development server to the IPv6 loopback address. The
// proxy publishes it over IPv4 or Docker's public interface.
const webTargetHost = process.env.LUMA_WEB_TARGET_HOST || "::1";
const audioTargetHost = process.env.LUMA_AUDIO_HOST || listenHost;

const server = http.createServer((request, response) => {
  const isArtwork = request.url?.split("?")[0] === "/artwork";
  const upstream = http.request({
    hostname: isArtwork ? audioTargetHost : webTargetHost,
    port: isArtwork ? 8765 : targetPort,
    method: request.method,
    path: request.url,
    headers: request.headers,
  }, (upstreamResponse) => {
    const isStylesheet = request.url?.split("?")[0].endsWith(".css");
    const contentType = String(upstreamResponse.headers["content-type"] || "");
    if (isStylesheet && contentType.includes("javascript")) {
      let source = "";
      upstreamResponse.setEncoding("utf8");
      upstreamResponse.on("data", (chunk) => { source += chunk; });
      upstreamResponse.on("end", () => {
        const cssModule = source.match(/const __vite__css = ("(?:\\.|[^"\\])*")/s);
        if (!cssModule) {
          response.writeHead(502, { "content-type": "text/plain; charset=utf-8" });
          response.end("Luma could not prepare the stylesheet.");
          return;
        }
        const headers = { ...upstreamResponse.headers, "content-type": "text/css; charset=utf-8" };
        delete headers["content-length"];
        delete headers["content-encoding"];
        delete headers["transfer-encoding"];
        response.writeHead(upstreamResponse.statusCode || 200, headers);
        response.end(JSON.parse(cssModule[1]));
      });
      return;
    }
    response.writeHead(upstreamResponse.statusCode || 502, upstreamResponse.headers);
    upstreamResponse.pipe(response);
  });

  upstream.on("error", (error) => {
    if (!response.headersSent) response.writeHead(502, { "content-type": "text/plain; charset=utf-8" });
    response.end(`Luma web todavía está iniciando: ${error.message}`);
  });
  request.on("error", () => upstream.destroy());
  response.on("error", () => upstream.destroy());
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
  socket.on("error", () => upstream.destroy());
  upstream.on("close", () => socket.destroy());
});

server.on("clientError", (_error, socket) => socket.destroy());

server.listen(listenPort, listenHost, () => {
  console.log(`Luma proxy: http://${listenHost}:${listenPort} -> http://${webTargetHost}:${targetPort}`);
});
