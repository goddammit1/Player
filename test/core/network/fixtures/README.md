# TLS fixtures for proxy tests

`localhost-cert.pem` and `localhost-key.pem` are a self-signed certificate and
key for `localhost` / `127.0.0.1`, used only by
`test/core/network/socks5_tunnel_test.dart` and
`test/core/network/proxy_http_client_test.dart` to prove that HTTPS works
through SOCKS5 and HTTP CONNECT. They are test data, not application secrets.
