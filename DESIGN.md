# PulseLog Design System (Modern Health Bento)

Inspired by current top-tier mobile health apps: **Apple Health**, **Bevel**, **Waterllama**, and modern **Figma Bento** fitness kits.

## Palette
- **Light Canvas**: `#F2F4F8` (crisp cool pearl)
- **Card Surface**: `#FFFFFF` (pure white, subtle soft shadow, no heavy borders)
- **Dark Canvas**: `#0B0F19` / **Surface**: `#141926`
- **Primary Ink**: `#0F172A` / **Secondary**: `#64748B` / **Muted**: `#94A3B8`
- **Hairline Divider**: `#E8ECF2`

### Vibrant Domain Accents (White icon on solid/gradient rounded square, Apple Settings style)
- **喝水 (Water)**: `#0A84FF` → `#38BDF8`
- **饮食 (Diet)**: `#F59E0B` → `#FB923C`
- **睡眠 (Sleep)**: `#5E5CE6` → `#818CF8`
- **运动 (Workout)**: `#10B981` → `#34D399`
- **体征 (Vitals)**: `#F43F5E` → `#FB7185`
- **档案 (Archive)**: `#334155` → `#64748B`

## Key Structural Patterns
1. **Horizontal Week Day Strip** with interactive date switching and logged-activity dots.
2. **Hydration dial** on a pale sky surface. The outer arc and wave share the user's configured goal. Keep the quick-add buttons in one row.
3. **True 2×2 Bento Grid** with embedded mini visualizations (meal illustration, seven-day sleep and exercise bars, latest weight measurements).
4. **Grouped Inset Lists** (one white rounded container per group with hairline dividers — zero box soup).
5. **Floating Pill Bottom Navigation Bar** detached cleanly above the gesture bar.

## Habit summaries

- The assistant groups four shortcuts in a single surface. Each shortcut names the measurement period and opens the matching Life tab. The camera action uses a warm apricot background and a locally bundled meal illustration.
- Show energy in kcal and macronutrients in grams. A dash indicates missing values. An explicit zero stays visible. Do not assume a daily calorie or macro target.
- The activity chart ends on the selected local day. Its green line shows logged minutes, with a date and exact duration on selection. Leave days without logs unscored. The chart does not estimate exercise readiness.
- Use one PulseAddButton for each recording screen. Keep it beside the date on Today and in the app bar for Life, Vitals and Visits. Empty states use a local record illustration and only add a button for distinct actions such as clearing a filter.
- Today keeps the active day independent of the timeline range and category. Opening a quick action carries the day into the form. Manage wearables from the profile.
- The assistant shows examples as editable drafts. Show “长按发图 →” beside the send arrow for four seconds on first use. A tap on the empty send button brings the hint back. Long-press the arrow to choose the camera or gallery. A tap sends the draft. Only show the thumbnail and remove action after an image is selected. The meal card shares this draft.
- Keep setup out of the unconfigured assistant header. When a send needs a model, show a tappable prompt above the composer for four seconds. Keep the draft on return from settings.
- Profile counts link to visits, lab reports and follow-ups. Health card, medications and follow-ups share a segmented view that opens on the requested section.

## Life and sleep

- Life, Vitals and Profile share a 60-pixel toolbar, a 25-pixel title and 18-pixel side margins. Life and Vitals use 48-pixel section controls. The add button uses a 36-pixel tonal surface inside a padded touch target. Its accent follows the selected habit.
- On entry, the sleep columns rise from the baseline in weekday order over 760 ms. Focus fades adjacent bars, never their labels. Respect the platform setting for reduced motion. Do not loop the chart.
- Life tabs use icons and one moving selection indicator. Sleep and exercise have finite vector animations that frame the metric. The night view highlights naps with gold dots. Drag to inspect a day, tap a stage to inspect its proportion, and tap a signal for the range if recorded.
- The stage ring divides reported stage minutes only. Nutrition segments compare grams of recorded macros. Neither represents a daily goal. Quick-add glass sizes correspond to 200, 300 and 500 ml.
- Only draw the stage distribution when stages are available. Daily minimum heart rate and explicitly reported resting heart rate use different labels and series.

## Profile and navigation

- Keep the health card and its three linked counts together. Place the latest visit and active medication count in adjacent illustrated shortcuts. Keep configuration, watch connection and app lock states in one list. Move the state below its label if space is tight.
- The dock aligns with the main cards. Its blue selection indicator keeps six pixels of horizontal clearance and five vertically. It slides between tabs unless reduced motion is on.

## Recent vital records

- Show the measurement date once. Align oxygen saturation, daily minimum heart rate, and resting heart rate in separate columns. Use a blue drop, rose heart, and indigo pulse in the header. Keep a dash in an empty cell so readings stay aligned across dates.
- Give each device its own row. Show the latest reading, local time and sample count. Draw a short trend only for multiple samples of the same metric and unit. The detail view shows the daily range and individual readings, newest first.
- Open a synced cell to delete one sample or undo a deletion. Keep manual entries and paired blood pressure readings independently swipeable.

## Scene illustrations and feedback

- Use the warm bowl for meals, the crescent for sleep, the sunlit ridge for exercise, and the cream dial scale for weight. Other vitals use the icon of the selected measurement. Carry the same scene into its compact card on Today. The paper plane leads to the health folder in Profile.
- Keep measurements, units and dates visible while scenes move. The scale needle follows the selected weight. Leave it hidden without a reading. Plot weight on a time axis. Drag horizontally to inspect a point, tap 最新 to reset, and let vertical drags scroll the page.
- Play ambient motion once on entry. Repeat only during pending operations such as sync or assistant processing. Water feedback follows a successful write. Reduced motion keeps the final state visible.
- Weight entry accepts direct typing and 0.1 kg adjustments on the ruler. Previous weight stays a reference until the user taps or adjusts it.
- Build each main page on its first visit and retain its navigation state. Separate illustrated backgrounds from text and controls with repaint boundaries.
