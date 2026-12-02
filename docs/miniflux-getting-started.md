# Miniflux Getting Started

Miniflux is a minimal RSS reader. It is **off by default** and, once enabled,
available only on the local network or through Tailscale:

```text
http://rss.home.arpa
```

The desktop uses the web UI; phones use a native client against the same
server, so read state stays in sync.

## Enable It

1. Create the admin credentials file on the server (root owned, not in the Nix
   store):

   ```bash
   sudo install -d -m 0750 /var/lib/secrets
   printf 'ADMIN_USERNAME=admin\nADMIN_PASSWORD=%s\n' 'your-admin-password' \
     | sudo install -m 0400 /dev/stdin /var/lib/secrets/miniflux-admin
   ```

   Miniflux creates this admin on first start; changing the file later does
   not change an existing user's password.

2. Turn it on in your private `local.nix`:

   ```nix
   server.miniflux.enable = true;
   ```

3. Apply the config:

   ```bash
   sudo nixos-rebuild switch --flake <your-private-config>#family-server
   ```

## Feeds

Open `http://rss.home.arpa`, log in as `admin`, and add feeds under
**Feeds → Add feed**. A site's normal address is usually enough: Miniflux
discovers the feed itself. A whole list moves in as OPML under
**Feeds → Import**. GitHub releases of any project follow the pattern
`https://github.com/<owner>/<repo>/releases.atom`.

## Mobile Clients

Clients talk to Miniflux through one of its APIs. In **Settings →
Integrations**, enable the **Google Reader API** (or **Fever**) and set a
username and password for it; these are separate from the web login.

Then point the client at `http://rss.home.arpa`. Some clients only accept
`https://` server URLs. Those do not work with a private deployment
(`server.enablePublicTls = false`).

## Storage and Backups

- Miniflux keeps everything (feeds, entries, read state) in a local PostgreSQL
  database. Nothing lives under `/srv`.
- **Backups:** when Miniflux is enabled, its database is dumped to
  `/srv/backups/database-dumps/<timestamp>/miniflux.sql` before each
  `family-local` run (see [modules/maintenance.nix](../modules/maintenance.nix)),
  and the dump rides along with the Borg backups.

To check a dump, restore it into a scratch database:

```bash
sudo -u postgres createdb miniflux_restore_test
sudo -u postgres psql -q miniflux_restore_test < /srv/backups/database-dumps/<timestamp>/miniflux.sql
sudo -u postgres psql miniflux_restore_test -c 'select title, feed_url from feeds;'
sudo -u postgres dropdb miniflux_restore_test
```

## Troubleshooting

```bash
dig rss.home.arpa
curl -I http://rss.home.arpa
systemctl status miniflux.service
journalctl -u miniflux.service --since '15 min ago'
```

Official docs: <https://miniflux.app/docs/>
