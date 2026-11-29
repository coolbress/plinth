### Added

- `/plinth:new-project` takes `--render-worker` for a `backend` on GitHub
  (#1072): the project runs all the time as a Render background worker, a
  bot or a service, about US $7 a month with no free instance. The template
  renders the worker's entry point, its tests with fake messages and no
  token, `render.yaml` with the token as a secret with no value, a privacy
  notice to fill in, and a page each on connecting a Discord, Slack or
  Telegram bot (coolbress/plinth-template#376, #377, #378). The token is never
  asked: the closing lines say it goes into Render, never into the chat.
  A description about a Discord, Slack or Telegram bot is recommended
  `backend` with `--render-worker` and pointed at the platform's page, and
  the prerequisites line names the bot token and the Render account.
  `--no-render-worker`, the default, stops at the container image, as
  before. The GitLab door refuses `--render-worker` before anything is read,
  and the template refuses the name `bot` with it. The template plinth
  renders today does not ask the question yet, so until the pin is raised
  `--render-worker` stops before anything is created, saying the template
  does not ask `render_worker`.
