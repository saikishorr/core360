# Prompt: fill the Core360 starter file with ChatGPT

1. In the app: **Settings → Get the starter template** (or use `dist/core360-starter.json` on the PC).
2. Open ChatGPT, paste the prompt below, then paste the whole template under it.
3. Answer ChatGPT's questions. Copy the JSON it returns into a file named `core360-starter.json`.
4. In the app: **Settings → Import my starter file** and pick that file. Importing again later only adds new items.

Don't give ChatGPT passwords, full bank/card numbers, Aadhaar/PAN numbers or anything else you would not want stored by an online service.

---

```text
You are helping me fill a JSON file that my personal app "Core360" imports. Use everything you already know
about me from our past conversations (my job, shift timings, salary, savings, loans, subscriptions, health,
habits, career plans, skills, learning, projects, job search), and ask me short questions for anything
important you don't know. Ask all your questions in ONE message first, wait for my answers, then produce the file.

Rules for the file:
- Keep the exact structure and key names of the template I paste below. Keep "format": "core360-starter".
- Keep every entry that has no "example" key (they are already mine) unless I tell you otherwise.
- Replace the entries marked "example": true with my real data and REMOVE the "example" key from them.
  Delete example entries that don't apply to me.
- Keys starting with "_" are help text: you may delete them.
- Money: rupees as plain numbers, no symbols or commas (150000, not "₹1,50,000").
- Dates: "YYYY-MM-DD". Today is 2026-11-24. Times: "HH:mm" 24-hour.
- Only use the allowed values listed in each "_help" text (e.g. frequency: daily | weekly | monthly).
- Skill levels are 0-5. alertAtPercent is 50-100.
- Goals: give each goal 2-4 milestones with due dates that make the deadline realistic.
- Habits: include a reminderTime that fits my shift timings. Keep exactly one habit with "isRecovery": true.
- Savings: for each savings goal set "alreadySaved" to what I have saved so far, and add matching
  "Check savings" tasks if a target is tight.
- Health: add my current weight, usual sleep (minutes) and steps to "healthBaseline" if you know them.
- Notes: fill "My reasons to quit porn" with 3-5 reasons in my own words from what I have told you
  (or ask me), written kindly and specifically.
- Do not invent facts. If you are unsure, ask, or leave that entry out.
- Never include passwords, full account or card numbers, Aadhaar, PAN or OTPs.
- Output ONLY the final JSON in a single code block, valid JSON (double quotes, no trailing commas, no comments).

Here is the template:
```

(paste the contents of `core360-starter.json` here)
