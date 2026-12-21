# Demo server

`mvn exec:java@test-server -pl :image-server` → http://localhost:9090/valbum/ (port 9090), admin
seat code `ABCD-EFGH`. Running the jar by hand needs `--contextpath valbum` and a scratch copy of the
library without `.valbum`, or no seat code is printed.

It does not hot-reload, and it creates an empty `.upload` directory in the fixture album: remove it
before committing. Stop it by port: `kill $(ss -ltnp | grep ':9090' | sed -E 's/.*pid=([0-9]+).*/\1/')`.
A `curl -d` POST needs `-H 'Content-Type: application/json'`, or Jetty consumes the body as form
fields and the servlet answers 400.
