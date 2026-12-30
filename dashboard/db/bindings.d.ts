// The optional preview database is injected by Sites when configured.
declare namespace Cloudflare {
  interface Env {
    DB?: D1Database;
  }
}
