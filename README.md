# Support Incident Tracker for n8n

When three different customers report the same checkout error in 15 minutes, this free n8n workflow flags a possible incident in Discord. Retrying a request with the same event ID doesn't create another ticket or inflate the customer count.

**[Download the free ZIP](https://github.com/aomizuki0307/n8n-support-incident-tracker/releases/latest/download/Support-Incident-Tracker-Free.zip)** · [Setup guide](Guide.md) · [Watch the walkthrough](https://www.youtube.com/watch?v=1DJJ6XdLHJI)

## Try the free workflow

Start with self-hosted n8n, an empty PostgreSQL database and a private Discord channel. Follow the [setup guide](Guide.md#install), then send the [five sample requests](example-events.json). One is a retry, so you should see four tickets and one incident.

Free includes reminders for unacknowledged tickets and a daily summary. You can run it without AI or a GitHub account. [Free edition license](License.txt)

## Support Incident Tracker Pro

If your team tracks fixes in GitHub, Pro opens one issue per new incident and posts updated customer counts on that issue. When engineering closes it, an hourly check queues a Discord reminder for support to follow up. Your team decides when to resolve each ticket.

[Watch the Pro demo on YouTube (1:28)](https://www.youtube.com/watch?v=qTDdUu3SEvU)

Pro includes the full workflow and a guide to upgrading from Free. A one-time payment of US$15 covers internal use by one organization.

**[Get Support Incident Tracker Pro on Gumroad](https://yamaguchi346.gumroad.com/l/support-incident-tracker-pro)** · 14-day money-back guarantee
