const http = require("node:http");

const counts = new Map();

http.createServer((req, res) => {
  if (req.url === "/health") {
    res.writeHead(200).end("ok");
    return;
  }
  if (req.url.startsWith("/stats/")) {
    res.writeHead(200).end(String(counts.get(req.url.slice(7)) || 0));
    return;
  }
  if (req.url !== "/record" && req.url !== "/empty") {
    res.writeHead(404).end();
    return;
  }

  const id = req.headers["x-test-request-id"];
  if (!id) {
    res.writeHead(400).end("missing request ID");
    return;
  }
  req.resume();
  req.on("end", () => {
    counts.set(id, (counts.get(id) || 0) + 1);
    if (req.url === "/empty") {
      res.writeHead(204).end();
    } else {
      res.writeHead(200, { "Content-Type": "text/plain" }).end("upstream response");
    }
  });
}).listen(3000, "0.0.0.0");
