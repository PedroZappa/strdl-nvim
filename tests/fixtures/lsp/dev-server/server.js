/**
 * Deterministic stand-in for a development LSP server executable.
 *
 * Used only as a fixture for health-reporting tests: it is supplied to
 * `strdl.config` as the configured LSP `cmd` so `health.report()` can describe
 * the command and its executable without launching anything. In production a
 * configured command speaks LSP over stdio JSON-RPC with the published
 * `strudel-lsp-server`; this fixture deliberately implements none of that
 * protocol. No real server process is started, no stdio session is opened and
 * no network or browser service is contacted, so results are reproducible and
 * the test gate stays fully offline. The file intentionally has no executable
 * logic.
 *
 * @module tests/fixtures/lsp/dev-server/server
 */
// Deterministic fixture for health reporting; never executed as a server.
