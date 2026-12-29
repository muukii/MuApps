# Dusklit for the web

The light of the app in `../../ios/AmbientLight/Sources`, as a static page without a build step. The controls
use the web part of [mu-ui](https://github.com/muukii/mu-ui), copied into `mu-ui/`.

## Run it

```bash
python3 -m http.server 8427 --directory apps/web/AmbientLight
```

Open `http://localhost:8427`. Browsers only offer location, the wake lock and full screen
on `localhost` or over HTTPS.

## Where things are

- `src/sky/` and `src/light/shader.js` are ports of `../../ios/AmbientLight/Sources/Sky`, file by file. The
  Swift and Metal files explain the light. Change them first.
- `src/light/stage.js` puts the light on the display and fades between two looks.
- `src/controls/` holds the ruler, the pictures of the looks, the timer and the settings.
  `src/main.js` connects them.
- `src/controls/button.js` puts mu-ui's button in place of an element in `index.html`.
- `styles.css` holds the layout and the parts that mu-ui does not have: the ruler, the
  pictures, the panel and the settings. They use mu-ui's colors, text sizes and spacing.

## Update mu-ui

`mu-ui/` holds unchanged copies from commit `4e12cdb`. Do not edit them.

1. Copy the files of the same names from
   `plugins/mu-design-system/skills/mu-design-system/assets/web/` in mu-ui. Some are in
   folders there and lie side by side here.
2. Run the tests below. `tokens.js` and `semantics.js` add their styles to the page, and
   `_headers` allows them by hash. If a style changed, `mu-ui.test.js` fails. Put the new
   hash into `_headers`.
3. Write the new commit above.

## Check it against the app

`tests/reference/reference.json` holds what the app's own Swift and C++ code calculates and
draws at fixed moments. After a change to the light in `../../ios/AmbientLight/Sources/Sky`:

1. Rebuild the reference, on a Mac with Xcode.

   ```bash
   apps/web/AmbientLight/tests/reference/make.sh
   ```

2. Compare the calculation. This needs Node.js 22.7 or later.

   ```bash
   node --test 'apps/web/AmbientLight/tests/*.test.js'
   ```

3. Compare the light: run the page as above and open `http://localhost:8427/tests/light.html`.
   Every picture must be within 2 of 255 steps.

## Deploy it

Cloudflare Workers serves this folder without a script. `wrangler.jsonc` names the Worker,
`_headers` sets the response headers, and `.assetsignore` keeps the tests out. Sign in once
with `npx wrangler login`, then:

```bash
npx wrangler deploy --cwd apps/web/AmbientLight
```

The site is <https://dusklit.mu-2bd.workers.dev>. Nothing deploys on its own after a merge.
For about a minute after a deploy, some files can be missing. Check the site after that.
