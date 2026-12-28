# grovegame.app

The Grove landing site, as the flat files the host serves:

| File | What it is |
| --- | --- |
| `index.html` | Home page, with the live hero demo (an HTML rebuild of the app's snap → choose → name → Grove flow) |
| `privacy.html` | Privacy policy |
| `press.html` | Press & media kit |
| `hero-hedgehog.mp4`, `hero-hedgehog.webm` | The camera clip the hero demo plays (Pexels, free to use). Must sit next to `index.html`. |

`terms.html`, the favicons and `og-image.png` already live on the server and
aren't tracked here. The deploy script never deletes anything on the server.

## Deploying (from a Mac)

1. One time: copy `deploy.env.example` to `.deploy.env` and fill it in from
   FileZilla's Site Manager entry for the site. For FTP/FTPS, store the
   password in the Keychain:
   `security add-generic-password -s grove-deploy -a "<user>" -w`
   (SFTP uses your SSH key instead.)
2. `website/deploy.sh --dry-run` to see what would be sent.
3. `website/deploy.sh` to back up the server's current copies to
   `website/.backup/<timestamp>/`, upload, and check the live site.

Upload just some files with `website/deploy.sh index.html`.
