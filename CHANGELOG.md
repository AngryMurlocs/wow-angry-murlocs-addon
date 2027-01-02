# AngryMurlocs Changelog

## 2.0.0-beta.1

This is a test version. Your lists and settings from 1.0.8 are kept. Please tell us on our Discord what does not work.

- All new look: the guild banner is the menu, with Overview, Guild, Workshop, Wanted, Guild bank and Settings in one calm window
- One search field finds recipes, orders, members, wanted players and bank items at once
- New guild page: everyone with rank, level, zone and role, and professions with skill and specialization. Enter your own role and main, and twinks show who they belong to
- Add a second role next to your main one; officers can fill in role and main for members who have not done so
- Click a member to open their profile: professions with all recipes, main and alts, open orders, and what they did lately
- Workshop orders are visible to everyone, and there is nothing to switch on before you post or help. A new order just needs an item and an amount
- Wanted players get a poster with their last sighting, last kill and victims, and a button that shows the spot on the map
- New guild bank page: see what is in the bank from anywhere, with a history that goes back further than the game's own log. You see exactly the tabs you may open in the game
- Request an item from the guild bank with one click. Whoever may take it out approves it and hands it over, and can look up later who got what
- New notifications for level-ups, deaths, sightings, new orders and bank requests. They stay quiet in combat, and a click opens what it is about
- Notification sounds use the sounds of the current game client again, with many more to choose from, including murlocs, a peon and the Horde. Every notification starts with a murloc call, which you can change or switch off in the settings
- Settings in four clear areas: profile, notifications, map, window and help. Test every notification with its sound, set the size of notifications and map pins with a slider, and choose the sound channel
- New options: only see every tenth level-up, and keep quiet in dungeons and raids
- A short opening show with a piece of our own guild song greets everyone once after the update. Skip it any time, or watch it again with `/am intro`
- A quick hands-on tour shows you around. A card on the overview helps you set up your character: role, main and what the guild sees of you. Nothing of it is a must, and you can start the tour again in the settings
- Listen to our guild song: in the settings, with `/am song`, or by clicking the murloc on the banner
- After an update, the overview points to a short list of what is new. You find it in the settings at any time
- Guild map pins stay at the last known spot until that person moves, goes offline, or stops sharing. Hover shows how old the last ping is
- To ask a crafter, whisper them or turn the recipe into an order. The prepared request text and the filter by minimum skill are gone
- The murloc calls in chat and their key bindings are gone
- Your lists and settings are kept, and guildmates with version 1.0.8 still exchange data with you

## 1.0.8

- Priests no longer trigger a second death notification when Spirit of Redemption ends.

## 1.0.7

- Death toast can show a readable boss or spell name even when the killer is unclear

## 1.0.6

- Guild roster updates no longer error

## 1.0.5

- When someone comes online, workshop pledges and Wanted updates arrive completely, and guild lists stay smoother

## 1.0.4

- Guild lists and the overview stay responsive when positions, sync status, or workshop jobs arrive

## 1.0.3

- Wanted and workshop no longer error when the guild roster updates

## 1.0.2

- Main window layout cleaned up: workshop left navigation, clearer Overview sections, and tighter Wanted and Settings panels
- Creating a workshop job is clearer: presets keep separate drafts, Publish sits in the footer, quantities and appointments use plain local fields, and leaving asks before discarding edits
- Item suggestions close when you pick one
- Enchant recipe picker no longer errors when opened

## 1.0.1

- The minimap button shows how many new guild workshop jobs you have not opened yet
- Workshop deliveries credit the correct item when a job asks for more than one
- Withdrawing a pledge frees the reserved amount for everyone in the guild
- Other mail no longer counts as a workshop delivery; you confirm the matching send
- Creators can confirm mail and guild-bank deliveries from the job menu, even without an automatic notice
- Confirmation menu lines name the helper, amount and item
- Enchant workshop jobs keep their recipe and show under the right filters
- Finished jobs no longer block new ones; only open jobs count toward the limit
- If a job could not be sent, you see that and can try again
- After being offline, open workshop jobs catch up from guildmates who share the board
- A death while leaving or rejoining the guild no longer posts Wanted or death mail to the wrong roster
- Wanted sync no longer treats an incomplete reply as finished

## 1.0.0

- The raid loot window is gone: no more loot master, roll calls, roll window or export string for murlocs.eu. Raids and loot are now organised through RaidSignup
- Saved loot evenings are removed from your saved data
- The empty Raids tab in the main window is gone
- Only officers can mark workshop jobs as Raid; the raid lead no longer can

## 0.13.3

- Dying while mind-controlled, or to a guild or group member, no longer puts the killer on the Wanted list
- Guild members are removed from the Wanted list and can no longer be added to it

## 0.13.2

- Officers (Gezeitenorakel, Orakel, Gezeitenlord) can open the loot window in a raid and track loot for the export without handing it out

## 0.13.1

- Overview lists open raid and standing workshop jobs for everyone, above your own pledges
- Overview job rows show the type badge (Raid, Standing, Item, Enchant) like the workshop board

## 0.13.0

- Workshop job detail uses Manage request in the header instead of a second button at the bottom; prepare-delivery fits its label in the row
- Workshop amount picker sits in the item row next to I’ll help, instead of covering the list
- You can pledge per item on a workshop job; each needed item has its own I’ll help / prepare button
- Workshop job detail shows delivery as a clear row with a mail, guild-bank, or hand-over icon, and uses slightly larger text
- Workshop job detail lists each needed item with its icon instead of a plain text bullet list
- Item and raid workshop jobs skip the title field and show the item list instead; enchant jobs use a categorized enchant picker with spell tooltips from known recipes
- Enchant picker names and categories follow your client language, and include known guild Enchanting recipes
- Workshop Open shows jobs for your professions; All shows every open job; item and enchant pickers only list what guild crafters know
- Raid workshop jobs ask for a title and skip the help/offer choice
- Standing tasks skip help/offer and let you pick a profession symbol for the board list
- Workshop board labels each job as Raid, Item, Enchant or Standing; raid jobs stay pinned on top and stay visible to everyone
- Board rows with several items show those item icons side by side; several professions still show profession icons (smaller from four up)
- Overview shows your open workshop pledges under For you, with Guild news from the same live guild feed
- Main tabs are Overview, Guild Workshop, Wanted, Raids (placeholder), and Settings, with gold titles and green active tabs
- Panel buttons keep the classic stone look, with gold labels
- New workshop requests start from a template: item or enchant for everyone, raid job or standing task for officers
- Workshop board and job detail match the denser guild layout; amount picker sits in the job detail, and Back returns to the board or Overview depending on how you opened the job
- Professions tab is now the Guild Workshop, with a board for shared crafting jobs plus the familiar crafter list and recipe search
- You can join or leave the workshop under Sharing; profession sharing stays a separate setting
- Quantity jobs track shipments and confirmed deliveries so reserved amounts stay correct when pledges change
- Each workshop entry has its own short chat; recipe search can open a prefilled workshop request (publish only when you confirm)
- Workshop quantity jobs let you search items by name (with icons), pick a labeled delivery path and guild-bank tab, and show how many are still free
- A workshop entry can list several items with amounts; delivery matches any listed item, and you add more from the new-entry form
- Guild officers can post raid workshop jobs; officers and the raid lead can pin jobs so the board shows Raid above normal requests
- Workshop creators can delete their own open entry; helpers can withdraw a pledge (kept at least at already shipped amounts)
- Workshop board rows show icon, context, and a clear status (free / pledged / delivered / done / cancelled); detail no longer doubles Back
- Workshop detail shows one clear next step (help, prepare delivery, join appointment) with an amount picker; mail prep no longer books a shipment until send succeeds

## 0.12.3

- Loot list no longer adds the same item again for every roll and pick in group loot
- Items won with the normal group loot rolls are listed once, with the winner and their roll

## 0.12.2

- Profession recipes show the crafted item tooltip on hover, and material needs use your bag counts with alternatives and combined totals
- Enchant recipe hovers show the real spell effect and numbers from the game (not just the name)

## 0.12.1

- Level-up and death toasts can be scaled down to 10%

## 0.12.0

- New loot master window (`/am loot`): start need rolls, see every roll live, confirm the winner or pick someone else, or assign, disenchant or send items to the guild bank
- Raiders get a roll popup with the item and what they wear in that slot
- Awards are announced in raid chat; the window helps hand items over by master loot or trade and also notices trades made by hand
- Warning before the trade time of an item runs out (read from the item, up to four hours)
- "Create string" copies the evening's loot for murlocs.eu
- Only the raid lead or the loot master they name (or the master looter) can run loot and open the loot window; everyone in the raid still gets the roll popup
- When a winner opens a trade with the loot master, the items they won are put in automatically (you still accept yourself)
- "Give now" whispers the winner to come closer when they are too far away to trade
- Rolls now stay open until the loot master clicks "End roll"; a countdown (5 to 120 seconds) can be switched on in the loot window or with `/am loot countdown`
- Every loot step is announced in raid chat, so players without the addon can follow along: roll start, countdown, roll end, winner, ties, changed winner and hand-over

## 0.11.33

- Outdoor Murloc yell no longer spams addon-blocked errors when you press a key in combat
- Outdoor pending Murloc yell no longer flushes when you scroll the mouse wheel
- Public Murloc test yell mixes all lines (not only legends)
- Wiener Schmäh keybinds by category: Raid, Dungeon, Open World, Inn, Town (Esc → Key Bindings → AddOns)
- Extra Schmäh · Auto keybind picks Raid / Dungeon / Inn / Town / World from where you are
- Schmäh · Azeroth Auto keybind yells Azeroth jokes by where you are (same categories)
- Wiener Schmäh jokes rewritten (same categories)

## 0.11.32

- Guildmates with the same first name are no longer treated as you when the realm name is empty; older Wanted sightings/kills and recipe lists for a known character stay under today’s name

## 0.11.31

- Professions list no longer shows the same guildmate more than once

## 0.11.30

- Fixed warnings when loading Murloc yell key bindings.

## 0.11.29

- Outdoor Murloc yell after a click or key no longer spams addon-blocked errors in BugSack

## 0.11.28

- Death toasts keep full Forever names (first and last) and no longer cut letters in killer, pet, zone, or spell text
- Known older Wanted and profession lists for this guild restore automatically on login (no confirm popup)

## 0.11.27

- Wanted and profession lists show again when the realm name stays empty (Forever); confirm to restore older lists for this guild

## 0.11.26

- Wanted and professions no longer look empty when the realm name is missing at login
- Turning off death sharing no longer leaves a “dead” mark on a position update that was still waiting to send
- Wanted sync no longer reports success when records are missing; first-time sightings keep zone and time after sync
- Resetting toast look no longer stalls later death or level-up messages
- Stale relayed recipe lists after unlearn/relearn are ignored; recipe retries stay tied to the member you opened
- Map positions keep up while moving with busy guild traffic; joining a guild starts sharing again; nearby guildmates stay visible on the map
- Outdoor Murloc yells wait for a click or key (no more addon-blocked errors); the public test button still yells immediately
- You can bind keys for the public Murloc test yell and to cycle Off / Nerglish / Schmäh (Esc → Key Bindings → AddOns)

## 0.11.25

- Murloc yells: choose Off, classic Nerglish, or Austrian Schmäh (Options → Layout); public /y test button

## 0.11.24

- Optional rare Murloc yells (/y) on guild moments and idle lines (off by default); Options → Layout has enable + test yell

## 0.11.23

- Murloc chat style option and automatic murloc chat lines removed

## 0.11.22

- Death notices no longer show for battleground or arena deaths (Wanted already never counted them)
- Optional Murloc-style chat lines for guild level-ups, deaths, and Wanted sightings (Off / Subtle / Playful; default Off), with rare and legendary lines and safer text handling

## 0.11.21

- Recipe capture and normal refresh messages now appear under Options → Log instead of in chat; local diagnostics are available there too

## 0.11.20

- Fixed the "recipes captured" chat message still repeating while leveling a profession

## 0.11.19

- Leveling a profession no longer fills the chat with "recipes captured" messages

## 0.11.18

- Death and level-up messages no longer cover the release spirit window and other game dialogs

## 0.11.17

- Fixed duplicate death notifications for the same death

## 0.11.16

- Fixed some monster deaths appearing with an unknown cause

## 0.11.15

- Death and level-up toasts use the game font, so unusual letters in names stay readable
- Your own death and level-up no longer show on your screen; guildmates still see them
- A death to a player of the other faction names that player
- A death to a player's pet names that player, and an Alliance killer is shown in blue
- Guild head and body map pins no longer show a white circle behind the murloc
- Professions and recipes from French (and other) clients share the same guild rows as English and German
- Wanted sighting pins no longer have a dark outline glow around the crosshair

## 0.11.14

- Death and level-up messages can use the old bar look again (Appearance → Message style)
- Wanted sightings can appear as red crosshair pins on the world map for up to three hours

## 0.11.13

- Guild map pins and the main window stay smoother while many position updates arrive
- Recipe lists update in one pass when recipe data arrives, without extra stutter

## 0.11.12

- Guild recipe lists from members who are offline can fill in from others who already have them

## 0.11.11

- Missing recipe categories load again from the guild after catalogues arrive
- Guild recipe replies no longer skip, double-send, or fire for the wrong guild after a change

## 0.11.10

- Guild pins on the world map sit behind quest markers, chests, and pins from other addons

## 0.11.9

- Recipe categories can fill in from guildmates without also pulling materials
- Profession sharing off still lets you ask for recipe data; only your replies stop

## 0.11.8

- Map pins use new class murloc heads
- Map pins are larger by default
- Pin size can be set up to 40
- Murloc map pins no longer show a faded copy behind the icon

## 0.11.7

- Death messages use your language for cause labels when guildmates send structured deaths; older addon versions still get a readable cause string
- Browse each profession's recipes in collapsible categories

## 0.11.6

- Recipe data refresh waits for guild replies, then shows how many members and catalogues arrived
- Missing recipe names and materials keep loading in batches until complete or given up
- Own professions show when they still need a first scan, with a clearer capture confirmation
- Unchanged recipe lists are no longer resent automatically

## 0.11.5

- Whisper buttons in the professions list and recipe catalog work again
- Guild messages wait while the game blocks addon messages instead of getting lost

## 0.11.4

- The Discord button now copies the guild's new invite link
- Guild messages are no longer lost when the game limits how fast addons may send
- Level-ups above level 80 are shown
- Map icons of your old guild disappear right away when you change guilds
- Fixed a possible error when targeting other players

## 0.11.3

- Fixed a file problem that could make the game show the addon as out of date

## 0.11.2

- Death and level-up messages stay off when you turn them off, even if they were already waiting; previews no longer interrupt each other

## 0.11.1

- New look for death and level-up messages, with murloc artwork and a new font
- Death messages are easier to read: who died, the cause and the place each get their own line
- Level-up messages show the name in large letters above the new level

## 0.11.0

- The death message no longer guesses who or what killed you. If it is unclear, it says so.
- More reliable death messages, also in places without a zone name
- The addon tells you in chat when guild members use a newer version, so you know when to update

## 0.10.1

- The main window closes when you enter combat
- Overview and Settings can't be opened during combat

## 0.10.0

- New settings layout with a menu on the left: Sharing, Map, Level-Up, Death, Sightings and Interface
- Level-up and death messages: sound, size, duration and position each on one page
- Choose a sound for messages, listen to it first, and turn sounds on or off per message type
- Move the messages anywhere on screen and lock them in place, or reset position and size
- New: browse and search the recipes your guild's crafters know
- Clearer main window tabs

## 0.9.0

- Same changes as 0.8.3, released as a bigger update

## 0.8.3

- Guild members on the map now show as murlocs in their class colors
- When several members stand on the same spot, their icons spread out instead of covering each other
- Members standing apart stay where they actually are
- Icons stay in place when the map refreshes or you zoom

## 0.8.2

- Behind-the-scenes cleanup for better stability
- Minimap button and settings open more reliably
- The addon stays quiet when you are not in a guild

## 0.8.1

- Deaths caused by another player can now count towards the Wanted list again
- Deaths by monsters or falling show a message but don't count
- Shorter death messages

## 0.8.0

- Wanted sightings show how fresh they are: fresh, recent or old
- Guild map icons slowly fade out before they disappear. Hovering an icon brings it to the front.
- Professions list: see who is online, sort the list, and browse it page by page
- Death and level-up messages wait their turn instead of piling up, and wait until combat is over

## 0.7.0

- Fairer Wanted counting: each victim's kills are counted once, no matter how the news arrives
- Duels, battlegrounds and arenas never count. Neither do monsters or unclear deaths.
- Shift-click now hides a Wanted entry just for you instead of deleting it for the whole guild. `/am wanted unhide all` brings hidden entries back.
- Wanted list: pages, search, sorting by level or last seen, and more details per entry
- Guild data is shared once when you log in and when you change guilds, not on every loading screen. Use the sync button or `/am sync` to update manually.
- You can see how the data exchange with your guild is going
- Your own deaths are only shared while "Share guild deaths" is turned on
- Profession data is now kept separately for each guild
- `/am diag` shows local information for troubleshooting. Nothing is shared.
- All guild members should update: older versions can't exchange Wanted data with this one

## 0.6.1

- The Wanted list now works the same for everyone in the guild, with fixed rules
- Wanted players get a level and a rank: Markiert, Gesucht, Kopfgeld, Erzfeind, Gildenschreck
- Duels, battlegrounds and arenas don't count
- Better looking map icons, and the size setting now works for all icon styles

## 0.6.0

- Removed the Main/Twink and Craft features
- Fixed empty profession lists of other guild members
- Fixed your own name showing up twice in the professions list
- Lists line up neatly
- The Wanted list is kept after reloads and updates
- Guild data updates automatically after loading screens
- Professions and Wanted windows no longer open on top of each other

## 0.5.8

- `/am config` opens the settings
- Settings button in the main window
- Minimap button: left-click opens Wanted, right-click opens the main window

## 0.5.7

- Fixed guild map icons not showing up

## 0.5.6

- Bigger guild map icons

## 0.5.5

- Cleaner guild map icons without the round border

## 0.5.4

- Guild map icons keep their size when you zoom the map

## 0.5.3

- Level-up and death messages stay on screen longer

## 0.5.2

- Guild map icons now match the size of party icons

## 0.5.1

- Guild members on the map show as small murlocs for their class
- Icons keep their size while zooming
- More choice for the icon size

## 0.5.0

- Wanted sightings: when you target a Wanted player, your guild gets told where you saw them
- Settings for sharing and showing sightings
- Main/Twink: link your characters, visible to the guild
- Guild craft requests
- Data is kept separately for each guild
- More reliable sharing of long messages
- Bigger lists for bigger guilds

## 0.4.0

- First release: guild map icons, professions, Wanted list, death and level-up messages
