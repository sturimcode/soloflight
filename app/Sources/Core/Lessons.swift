/// Worked examples: made-up windows, what people said, and what was right. The model reads them once, before anything else.
///
/// A window is written as `part kind | name | value | marks | heading`. Marks: `*` selected, `-` gray, `~` scrolled out of sight, `!` has the keyboard.
/// `>` is what somebody said and `=` the name that was right. `on` is what a command was meant for, `then` comes after a name that couldn't be used yet,
/// and `with` is the answer to on or off, how far, which words, or whether to open it. `where` is the place of these words in a text, in which `^` is the cursor. `done`, `before` and `now` say what had been done for this request,
/// what had been asked before, and what was different in the window by then. `new` is something that had come up, written like the rest of a window.
let lessons = #"""
## Google Chrome | Garden chairs - Thistle & Oak - Google Chrome
toolbar button | Back
toolbar button | Reload
toolbar field | Address and search bar | thistleandoak.example/garden/chairs
tabs tab | Garden chairs - Thistle & Oak |  | *
content field | Search the shop
content button | Search
content link | Sign in
content link | Cart, 2 items
content menu | Sort by | Recommended
content checkbox | Folding | off |  | Filters
content checkbox | In stock only | off |  | Filters
content checkbox | Free delivery | on |  | Filters
content slider | Highest price in dollars | 100 |  | Filters
content menu | Color | Any |  | Filters
content link | Fold-flat garden chair, green, $39 |  |  | Garden chairs
content button | Add to cart |  |  | Fold-flat garden chair, green, $39
content link | Fold-flat garden chair with arms, green, $54 |  |  | Garden chairs
content button | Add to cart |  |  | Fold-flat garden chair with arms, green, $54
content link | Sunday lounger, oak, $95 |  |  | Garden chairs
content button | Sold out |  | - | Sunday lounger, oak, $95
content button | Email me when it's back |  |  | Sunday lounger, oak, $95
content link | Cushion for fold-flat chair, $12 |  | ~ | Goes well with
content button | Add to cart |  | ~ | Cushion for fold-flat chair, $12
content link | Delivery |  | ~ | Help
content link | Returns |  | ~ | Help
content link | Track an order |  | ~ | Help
content field | Email for 10% off |  | ~ | Newsletter
content button | Join |  | ~ | Newsletter
menu File | New Tab, New Window, New Incognito Window, Close Tab, Save Page As…, Print…
menu Edit | Undo -, Copy, Paste, Find…
menu View | Reload This Page, Zoom In, Zoom Out, Actual Size, Enter Full Screen
menu History | Back, Forward -, Reopen Closed Tab, Show Full History
menu Bookmarks | Bookmark This Tab…, Show All Bookmarks
menu Tab | Duplicate Tab, Mute Site, Pin Tab
menu Help | Google Chrome Help
> I'm not paying more than sixty for a chair
= Highest price in dollars [slider]
with 60
> just the ones that fold up please, the shed's tiny
= Folding [switch]
with on
> these are all over the place, put the cheapest at the top
before | I don't want to pay for delivery | set "Free delivery" to "on"
= Sort by [pop-up]
> I'll have the one with the arms
= Add to cart (Fold-flat garden chair with arms, green, $54)
> oh no, not that one, I don't want arms on it
before | I'll have the one with the arms | pressed "Add to cart" under "Fold-flat garden chair with arms, green, $54"
= take back the last step
> shame the wooden one's gone, can they let me know when they get more
= Email me when it's back
> let me see what I've picked out so far
= Cart, 2 items
> what if it's too big for the balcony, can I send it back
= Returns
> let me type something into the shop's search
= Search the shop [field]
with none of them
> put the green one in the cart
= ask which one
> do they sell parasols
before | the writing on here could be larger | pressed "View > Zoom In"
= Search the shop [field]
> only show what you've actually got, and it doesn't have to be free delivery
done set "In stock only" to "on"
now In stock only | = on
= Free delivery [switch]
with off
> folding ones, up to fifty dollars
done set "Folding" to "on"
done set "Highest price in dollars" to "50"
now Folding | = on
now Highest price in dollars | = 50
= all done

## Google Chrome | pebblesync: copy photos off any phone - Codebarn - Google Chrome
toolbar button | Back
toolbar button | Reload
toolbar field | Address and search bar | codebarn.example/pebblesync
tabs tab | pebblesync: copy photos off any phone - Codebarn |  | *
content field | Search Codebarn
content button | Search
content link | Sign in
content tab | Files |  | * | pebblesync
content tab | Issues, 23 open |  |  | pebblesync
content tab | Discussions |  |  | pebblesync
content button | Star, 1,204 | off
content button | Watch | off
content menu | Branch | main
content field | Find a file
content link | docs | folder |  | Files
content link | source | folder |  | Files
content link | CHANGELOG.md |  |  | Files
content link | LICENSE |  |  | Files
content link | README.md |  |  | Files
content link | Version 2.4.1, stable, 3 days ago |  |  | Releases
content link | Version 2.5.0 beta 2, for testers, yesterday |  |  | Releases
content link | All 38 releases |  |  | Releases
content link | Installing on a Mac |  | ~ | README
content link | Installing on Windows |  | ~ | README
content link | Known problems with older phones |  | ~ | README
content link | Buy the author a coffee |  | ~ | README
content link | More |  | ~ | People who helped
content link | Report a security problem |  | ~ | Footer
content link | Terms |  | ~ | Footer
menu File | New Tab, New Window, New Incognito Window, Close Tab, Save Page As…, Print…
menu Edit | Undo -, Copy, Paste, Find…
menu View | Reload This Page, Zoom In, Zoom Out, Actual Size, Enter Full Screen
menu History | Back, Forward -, Reopen Closed Tab, Show Full History
menu Bookmarks | Bookmark This Tab…, Show All Bookmarks
menu Tab | Duplicate Tab, Mute Site, Pin Tab
menu Help | Google Chrome Help
> how do I get this going on my computer
= Installing on a Mac
> I want the newest one, but not a test version
= Version 2.4.1, stable, 3 days ago
> it crashes every time I plug my phone in, has anybody else had that?
= Issues, 23 open [tab]
> are we allowed to use this at work
before | show me the files | pressed "Files"
= LICENSE
> where do they write down what changed each time
= CHANGELOG.md
> how many problems have they still got open
= just a question
> there should be a file called settings in here somewhere, find it
before | look for something that gets my photos off the phone | wrote "gets my photos off the phone" in "Search Codebarn", pressed "pebblesync"
= Find a file [field]
with settings
> go in the docs folder, wait, no, the one with the code in it
= source
> it's free? then I'd like to give whoever made it a few dollars
= Buy the author a coffee
> star this and tell me whenever something happens with it
done pressed "Star, 1,204"
now Star, 1,204 | = on
= Watch
> give them a star, they've earned it
done pressed "Star, 1,204"
now Star, 1,204 | = on
= all done

## Safari | The last people who lived in lighthouses - Lantern & Lane
dialog says | Before you read on: we and our 214 partners would like to store cookies, measure your visits and show you personal ads.
dialog button | Accept all
dialog button | Reject all
dialog button | Choose what to allow
dialog link | See our partners
toolbar button | Back
toolbar button | Share
toolbar field | Address and search bar | lanternandlane.example/last-people-in-lighthouses
tabs tab | The last people who lived in lighthouses - Lantern & Lane |  | *
behind button | Sections
behind button | Search
behind link | Subscribe, $4 a month
behind link | By Orla Finch
behind button | Listen, 18 minutes
behind button | Save to my account
behind link | Photo: the north tower in winter
behind link | Map of all 31 towers |  | ~ | In this story
behind link | Read the comments, 56 |  | ~
behind link | Where we got our facts |  | ~
behind link | The woman who fixes foghorns |  | ~ | Read next
behind link | A night on the last mail boat |  | ~ | Read next
behind field | Email address |  | ~ | Letters from the lane
behind button | Send me the letter |  | ~ | Letters from the lane
menu File | New Window, New Private Window, New Tab, Close Tab, Export as PDF…, Print…
menu Edit | Undo -, Copy, Paste, Find…
menu View | Show Reader, Reload Page, Actual Size, Zoom In, Zoom Out
menu History | Show All History, Back, Reopen Last Closed Tab
menu Bookmarks | Add Bookmark…, Add to Reading List, Show Reading List
menu Window | Minimize, Mute This Tab
menu Help | Safari Help
> ugh, get that thing out of my way
= Reject all
> read it out to me while I do the dishes
= Listen, 18 minutes
then Reject all
> they can count me as a visitor, but no personal ads
= Choose what to allow
> two hundred and fourteen? who are all these companies
= See our partners
> how long is it if I listen instead
before | open the one about the lighthouses | pressed "The last people who lived in lighthouses"
= just a question
> I'll read this on the train, put it with the other things I'm saving in Safari
= Bookmarks > Add to Reading List
> never mind the lighthouses, shut this page
= File > Close Tab
> put this on my reading list and get rid of the cookie message
done pressed "Add to Reading List"
= Reject all
> add this to my reading list
done pressed "Add to Reading List"
= all done
> my grandfather kept a lighthouse, you know. thirty years, all on his own
= nothing

## System Settings | Displays
dialog says | Night Shift: makes the colors of your display warmer after dark.
dialog menu | Schedule | Sunset to Sunrise
dialog checkbox | Turn on until tomorrow | off
dialog slider | Color temperature, from less warm to more warm | 75
dialog button | Done
behind field | Search
behind row | Wi-Fi
behind row | Bluetooth
behind row | Battery
behind row | General
behind row | Accessibility
behind row | Appearance
behind row | Displays |  | *
behind row | Wallpaper
behind row | Notifications |  | ~
behind row | Sound |  | ~
behind row | Keyboard |  | ~
behind row | Printers & Scanners |  | ~
behind option | Larger text |  |  | Resolution
behind option | Default |  | * | Resolution
behind option | More space |  |  | Resolution
behind slider | Brightness | 85
behind checkbox | Automatically adjust brightness | on
behind menu | Color profile | Color LCD
behind menu | Refresh rate | 60 Hertz | ~
behind button | Advanced… |  | ~
behind button | Night Shift… |  | ~
menu System Settings | About System Settings, Hide System Settings, Quit System Settings
menu Edit | Undo -, Cut -, Copy -, Paste -, Select All -
menu View | Back -, Search -, Battery -, Bluetooth -, Displays -, Keyboard -, Sound -, Wi-Fi -
menu Window | Minimize, Bring All to Front
menu Help | System Settings Help, macOS Help
> everything looks so orange in the evening, not that much please
= Color temperature, from less warm to more warm [slider]
with 40
> I don't want this coming on by itself any more, ever
before | where can I make the screen warmer | opened "System Settings", pressed "Displays", pressed "Night Shift…"
= Schedule [pop-up]
> give me the warm colors now, only for tonight
= Turn on until tomorrow [switch]
with on
> the whole screen's too bright, it hurts my eyes
= Brightness
then Done
> my wireless headphones won't connect
= Bluetooth
then Done
> when does this thing switch itself on?
= just a question
> is it going to be cloudy tonight?
= open Weather
> better, but take a little more off
before | everything looks so orange in the evening, not that much please | set "Color temperature, from less warm to more warm" to "40"
now Color temperature, from less warm to more warm | = 40
= Color temperature, from less warm to more warm [slider]
with 25
> no, I liked it better the way it was
before | make it a lot warmer | set "Color temperature, from less warm to more warm" to "95"
now Color temperature, from less warm to more warm | = 95
= take back the last step
> make it less orange and then close this
done set "Color temperature, from less warm to more warm" to "45"
now Color temperature, from less warm to more warm | = 45
= Done
> stop it changing color at sunset
done set "Schedule" to "Off"
now Schedule | = Off
= all done

## Finder | House move
toolbar button | Back
toolbar button | Forward |  | -
toolbar menu | Group items | None
toolbar button | Share
toolbar button | Edit tags
toolbar field | Search
sidebar row | Recents |  |  | Favorites
sidebar row | Applications |  |  | Favorites
sidebar row | Desktop |  |  | Favorites
sidebar row | Documents |  |  | Favorites
sidebar row | Downloads |  |  | Favorites
content row | Bills | folder
content row | Budget 2026.xlsx | 48 KB
content row | Budget 2027.xlsx | 51 KB
content row | Contracts | folder
content row | Floor plan.pdf | 2 MB | *
content row | Letter to the landlord.docx | 22 KB
content row | Letter to the landlord (old).docx | 19 KB
content row | Moving van quote - Big Box.pdf | 310 KB | ~
content row | Moving van quote - Swift Wheels.pdf | 280 KB | ~
content row | Photos of the new house | folder | ~
content row | Photos of the old flat | folder | ~
content row | Spare keys.jpg | 1 MB | ~
content row | Things to sell.txt | 2 KB | ~
menu Finder | Settings…, Empty Trash…
menu File | New Finder Window, New Folder, Open, Get Info, Rename, Compress, Duplicate, Move to Trash
menu Edit | Undo, Copy, Paste, Select All
menu View | as Icons, as List ✓, as Columns, Show Path Bar
menu Go | Back, Enclosing Folder, Applications, Downloads
menu Window | Minimize
menu Help | macOS Help
> show me the pictures of the place we're moving to
= Photos of the new house
with opened or played
> which of these was the one from Swift Wheels
= Moving van quote - Swift Wheels.pdf
with something else
> what did Big Box want for the van again
= Moving van quote - Big Box.pdf
with opened or played
> open the letter to the landlord, the proper one, not the old one
before | go to the papers for the move | opened "House move"
= Letter to the landlord.docx
with opened or played
> the keys picture, I'm going to drag it somewhere, so just mark it for me
= Spare keys.jpg
with something else
> open the budget
= ask which one
> I need somewhere to put all the receipts, make me a folder
before | what does the floor plan look like | opened "Floor plan.pdf"
= File > New Folder
on nothing
> I'd sooner see little pictures of all these than a list
= View > as Icons
on nothing
> make me a second one of next year's budget, I always break something
= File > Duplicate
on Budget 2027.xlsx
> call the keys picture Front door
= File > Rename
on Spare keys.jpg
> we didn't take that flat, chuck this one out
= File > Move to Trash
on Floor plan.pdf
> throw away the old landlord letter
= File > Move to Trash
on Letter to the landlord (old).docx
> the internet's gone again, take me to where you pick the wifi
= open System Settings
> oh no no, I still need that, put it back
before | chuck this one out | pressed "Move to Trash"
now Floor plan.pdf | gone
= take back the last step
> throw away the old landlord letter
before | make a folder for the contracts | pressed "File > New Folder", wrote "Contracts" in "Name"
done pressed "Letter to the landlord (old).docx"
now Letter to the landlord (old).docx | selected
now Floor plan.pdf | not selected
= File > Move to Trash
on Letter to the landlord (old).docx
> throw away the old landlord letter
done pressed "Letter to the landlord (old).docx"
done pressed "Move to Trash"
now Letter to the landlord (old).docx | gone
now Floor plan.pdf | not selected
= all done
> go back to the papers for the move
before | open the photos of the new house | opened "Photos of the new house"
done pressed "Back"
= all done
> go back to the papers for the move and show me next year's budget
done pressed "Back"
= Budget 2027.xlsx
with opened or played
> call this one Old flat
before | I need a folder for the bills | pressed "File > New Folder", wrote "Bills" in "Name"
done pressed "File > Rename"
new content field | Name | Floor plan.pdf | !
now selected text | Floor plan
= Name [field]
with Old flat
> call this one Old flat
done pressed "File > Rename"
done wrote "Old flat" in "Name"
now Floor plan.pdf | called Old flat.pdf
= all done

## TextEdit | Speech for Saturday
selected text | Good evening everyone.
toolbar menu | Paragraph style | Default
toolbar menu | Font | Helvetica
toolbar menu | Typeface | Regular
toolbar field | Font size | 14
toolbar button | Text color
toolbar button | Highlight color
toolbar checkbox | Bold | off
toolbar checkbox | Italic | off
toolbar checkbox | Underline | off
toolbar button | Align left |  | *
toolbar button | Center
toolbar button | Align right
toolbar menu | Line spacing | 1.0
toolbar menu | Bullets and numbering | None
tabs tab | Speech for Saturday |  | *
tabs tab | Guest list
toolbar field | Find |  |  | Find bar
toolbar button | Previous match |  | - | Find bar
toolbar button | Next match |  | - | Find bar
toolbar checkbox | Replace | off |  | Find bar
toolbar button | Done |  |  | Find bar
content text | Document text | Good evening everyone. For those who don't know me, I grew up next door to Rosa, and I still have her bicycle. | !
menu File | New, Open…, Close, Save, Duplicate, Export as PDF…, Print…
menu Edit | Undo, Cut, Copy, Paste, Select All, Check Spelling…, Start Dictation…
menu Format | Bigger, Smaller, Copy Style, Make Plain Text
menu View | Actual Size, Zoom In, Zoom Out
menu Window | Minimize
menu Help | TextEdit Help
> make that bold, no, slanted, the slanty letters
= Italic [switch]
on the words "Good evening everyone."
with on
> put that line in the middle of the page
= Center
on the words "Good evening everyone."
> I have to read this standing up, those words should be larger
= Format > Bigger
on the words "Good evening everyone."
> the lines are too close together, give the whole speech double spacing
= Line spacing [pop-up]
on all of the text
> instead of that, say Good evening, friends
= type
with Good evening, friends
where instead of what is selected
> find me every place where I say Rosa
before | one point larger please | wrote "14" in "Font size"
= Find [field]
with Rosa
> I'm finished searching, take that strip away
= Done
on nothing
> on paper it's fine, but on this screen it's tiny
= View > Zoom In
on nothing
> ugh, no, that looks silly
before | put that line in the middle of the page | pressed "Center"
now Center | selected
now Align left | not selected
= take back the last step
> and again
before | those words should be larger | pressed "Bigger"
now Font size | = 15
= Format > Bigger
on the words "Good evening everyone."
> the lines are too close together, give the whole speech double spacing
done pressed "Select All"
now selected text | all of it
= Line spacing [pop-up]
on all of the text
> bold, and put a line under it
before | mark the first sentence | selected "Good evening everyone."
done set "Bold" to "on"
now Bold | = on
= Underline [switch]
on the words "Good evening everyone."
with on
> make the first bit stand out, nice and thick
done set "Bold" to "on"
now Bold | = on
= all done

## Lumen | beach.jpg
content button | Back
content button | Share
content button | Delete
content button | Auto Fix
content slider | Brightness | 50 |  | Light
content slider | Contrast | 40 |  | Light
content slider | Warmth | 20 |  | Color
content slider | Strength | 60 |  | Color
content menu | Style | None |  | Border
content slider | Width | 0 | - | Border
menu File | New Album, Open…, Export…, Print…
menu Edit | Undo Crop, Copy, Paste -
menu Image | Crop, Rotate Left, Rotate Right, Convert to Black & White, Show Details
menu View | Zoom In, Zoom Out, Show Grid ✓, Enter Full Screen
> she looks so pale, give it a warmer tone
= Warmth [slider]
with 40
> what are those lines all over my picture, I don't want them
= View > Show Grid
> which beach was this again, and what year
= Image > Show Details
> put an edge around it, five wide
before | which beach was this again, and what year | pressed "Image > Show Details"
= Width [slider]
then Style [pop-up]
> turn it to the left, no, to the right
done pressed "Image > Rotate Left"
= take back the last step
> turn it to the left, no, to the right
done pressed "Image > Rotate Left"
done took that back
= Image > Rotate Right

## Lumen | beach.jpg
dialog field | File name | beach | !
dialog field | Caption
dialog menu | Kind | JPEG
dialog button | Cancel
dialog button | Export
selected text | beach
behind button | Back
behind button | Share
behind button | Delete
behind button | Auto Fix
behind slider | Brightness | 50 |  | Light
menu File | New Album -, Open… -, Export… -, Print… -
menu Edit | Undo, Copy, Paste, Select All
menu Image | Crop -, Rotate Left -, Rotate Right -, Show Details -
menu View | Zoom In -, Zoom Out -, Show Grid ✓ -
> save this as a file and call it Beach for Ana
before | make a file of the other one and call it Harbor for Ana | pressed "File > Export…", wrote "Harbor for Ana" in "File name", pressed "Export"
done pressed "File > Export…"
= File name [field]
with Beach for Ana
> save this as a file and call it Beach for Ana
done pressed "File > Export…"
done wrote "Beach for Ana" in "File name"
now File name | = Beach for Ana
now selected text |
= Export
> make a file of it that says First swim of the year underneath
done pressed "File > Export…"
= Caption [field]
with First swim of the year
> get it ready to go out as a file, I'll do the name and all that
done pressed "File > Export…"
= all done

## Fieldnotes | Recordings
dialog says | Tip 3 of 8. Hold the microphone a hand's width from your mouth.
dialog button | Next Tip
dialog button | Close
behind button | Record
behind row | Interview with Joan, 14:02
menu File | New Recording -, Import… -
menu Edit | Undo -
menu View | Show List -
menu Window | Minimize
> start recording
= Record
then Close

## Google Chrome | Plan your trip - Harbor Ferries
content button | Back
content button | Reload
content field | Address and search bar | harborferries.example/plan
content tab | Harbor Ferries |  | * | Tabs
content button | Close |  |  | Tabs
content menu | From | Pier 4 |  | Plan your trip
content menu | To | Choose |  | Plan your trip
content field | Date | today |  | Plan your trip
content menu | Passengers | 1 |  | Plan your trip
content checkbox | Bring a bike | off |  | Plan your trip
content button | Search |  |  | Plan your trip
content link | Winter timetable |  | ~ | Good to know
content link | Refunds |  | ~ | Good to know
menu File | New Tab, New Window, Close Tab, Print…
menu Edit | Undo, Copy, Paste, Find…
menu History | Back, Forward -
menu Bookmarks | Add Bookmark…
> there'll be three of us
before | I'm leaving from pier four | chose "Pier 4" in "From"
= Passengers [pop-up]
> and what if I can't make it, do I get my money back
= Refunds
> find me a ferry to Marsh Island
= To [pop-up]
> no mom, I'm nearly done, five more minutes
= nothing
> close this and put some music on
done pressed "File > Close Tab"
= open Music
> the pointer on this computer is way too fast
= open System Settings
> is there anything about dogs on here, look for the word
= Edit > Find…
> open another tab and look up tide times for Marsh Island
= File > New Tab
> show me the page where I was planning the trip
before | open another tab and look up tide times | pressed "File > New Tab", wrote "tide times" in "Address and search bar"
done pressed "Harbor Ferries"
= all done
> show me the page where I was planning the trip, I want to see when they go in winter
done pressed "Harbor Ferries"
= Winter timetable
> is there anything about dogs on here, look for the word
done pressed "Edit > Find…"
new toolbar field | Find |  | !
new toolbar button | Previous match
new toolbar button | Next match
new toolbar button | Close find bar
= Find [field]
with dogs
> is there anything about dogs on here, look for the word
done pressed "Edit > Find…"
done wrote "dogs" in "Find"
new toolbar field | Find | dogs | !
new toolbar button | Previous match
new toolbar button | Next match
new toolbar button | Close find bar
= all done

## Google Chrome | New Tab - Google Chrome
toolbar button | Back |  | -
toolbar button | Reload
toolbar field | Address and search bar |  | !
tabs tab | Harbor Ferries
tabs tab | New Tab |  | *
content field | Search Google or type a URL
content button | Search by voice
menu File | New Tab, New Window, Close Tab, Print…
menu Edit | Undo, Copy, Paste, Find…
menu History | Back -, Forward -
menu Bookmarks | Add Bookmark…
> open another tab and look up tide times for Marsh Island
before | look for a ferry to Marsh Island | wrote "a ferry to Marsh Island" in "Address and search bar"
done pressed "File > New Tab"
= Address and search bar [field]
with tide times for Marsh Island
> I need an empty tab
done pressed "File > New Tab"
= all done

## Hearth | Home
sidebar row | Rooms |  | * | Sidebar
sidebar row | Cameras |  |  | Sidebar
sidebar row | Energy |  |  | Sidebar
content checkbox | Light | on |  | Kitchen
content slider | Brightness | 80 |  | Kitchen
content button | Brighter |  |  | Kitchen
content button | Dimmer |  |  | Kitchen
content checkbox | Light | off |  | Bedroom
content slider | Brightness | 30 |  | Bedroom
content button | Call Anna Bell |  |  | Family
content button | Call Anna Cole |  |  | Family
content button | Add Room
menu File | Add Room…, Add Lamp…
menu View | Rooms ✓, Cameras
> it's dark in the bedroom
= Light (Bedroom) [switch]
with on
> go to the rooms and turn on the light in the bedroom
= Rooms
then Light (Bedroom) [switch]
> where can I see all the lights we have
done pressed "Rooms"
= all done
> kitchen light on please
= all done
> kitchen at forty percent
before | turn on the light in the kitchen | set "Light (Kitchen)" to "on"
= Brightness (Kitchen) [slider]
with 40
> give Anna a call
= ask which one

## Quill | Letter to Sofia
selected text |
content text | Document | Dear Sofia, / thank you for the lovely weekend by the lake. I still dream of your lemon cake.^ / Love, Ines | !
content button | Bold
content button | Share
content menu | Text size | 12
menu File | New, Open…, Save…
menu Edit | Undo, Cut -, Copy -, Paste, Delete -, Select All, Find and Replace…
menu Format | Bold, Italic, Bigger, Smaller, Make List
menu View | Show Ruler ✓, Show Page List
> add a line at the end that says PS thanks again for the jam
= type
with PS thanks again for the jam
where on a new line at the end of the text
> new paragraph, the cat misses you too
= type
with the cat misses you too
where on a new line
> May 3 should go on top of all that
= type
with May 3
where at the start of the text
> replace lemon cake with apple pie
before | write love, Ines on a new line | wrote "Love, Ines" on a new line
= type
with apple pie
where instead of "lemon cake"
> before I forget, write how is your knee
= type
with how is your knee
where at the cursor
> the last line should just say Yours, Ines
= type
with Yours, Ines
where instead of the line "Love, Ines"
> the sentence with the cake has to go, say The cake was wonderful there
= type
with The cake was wonderful
where instead of the sentence "I still dream of your lemon cake"
> it was by the sea, not the lake
= type
with the sea
where instead of "the lake"
> put and Tom behind my name
= type
with and Tom
where after "Ines"
> where it says mountains, make that hills
= type
with hills
where nowhere, because what they mean isn't there
> put week instead of weekend everywhere
= Edit > Find and Replace…
on nothing
> we don't need the last line
before | make the greeting bold | selected "Dear Sofia,", pressed "Format > Bold"
= Edit > Delete
on the line "Love, Ines"
> mark the part about the cake for me
= only select some of the text
on the sentence "I still dream of your lemon cake"
> the whole paragraph about the weekend can go
= Edit > Delete
on the paragraph with "thank you for the lovely weekend by the lake"
> make the whole letter italic
= Format > Italic
on all of the text
> the greeting could be a size larger
= Format > Bigger
on the line "Dear Sofia,"
> put lemon cake in thick letters
= Format > Bold
on the words "lemon cake"
> does that still fit on one page
= View > Show Page List
on nothing
> how do you spell necessary
= just a question

## Quill | Letter to Sofia
selected text | all of it
content text | Document | Dear Sofia, / thank you for the lovely weekend by the lake. I still dream of your lemon cake. / Love, Ines | !
content button | Bold
content button | Share
content menu | Text size | 12
menu File | New, Open…, Save…
menu Edit | Undo, Cut, Copy, Paste, Delete, Select All, Find and Replace…
menu Format | Bold, Italic, Bigger, Smaller, Make List
menu View | Show Ruler ✓, Show Page List
> make the whole letter italic
done pressed "Edit > Select All"
= Format > Italic
on all of the text

## Jotter | Packing
sidebar row | Packing |  | * | Notes
sidebar row | Birthdays |  |  | Notes
toolbar button | New Note
toolbar button | Checklist
content text | Note | Packing / tent / two torches^ / rope / stove | !
menu File | New Note, Pin Note, Print…
menu Edit | Undo, Cut -, Copy -, Paste, Delete -, Select All
menu Format | Title, Heading, Bold, Checklist
> we need matches too
= type
with matches
where on a new line at the end of the text
> and batteries, but on a line of their own
before | we need a stove | wrote "stove" on a new line at the end of the text
done wrote "batteries" on a new line at the end of the text
now Note | = Packing / tent / two torches / rope / stove / batteries
= all done
> it isn't rope, it's string
before | and a stove | wrote "stove" on a new line at the end of the text
= type
with string
where instead of "rope"
> and gas, that goes right under the stove
= type
with gas
where on a line below "stove"
> the first thing on there has to be the map
= type
with the map
where on a line above "tent"
> make it three torches
= type
with three torches
where instead of "two torches"
> at the end of this line put and batteries
= type
with and batteries
where at the end of the line "two torches"
> change the sleeping bag to a blanket
= type
with a blanket
where nowhere, because what they mean isn't there
> green should stand in front of tent
= type
with green
where before "tent"
> I don't need the torches after all
= Edit > Delete
on the line "two torches"

## Quill
dialog menu | Paper | A4
dialog button | Cancel
dialog button | OK
behind field | Document | Dear Sofia, thank you for the lovely weekend
behind button | Bold
menu File | New -, Open… -, Save… -
menu Edit | Undo -, Copy -, Paste -, Select All -
menu Format | Bold -, Italic -, Bigger -, Smaller -
menu View | Show Ruler -, Show Page List -
> I want to see all the pages on the side
= View > Show Page List
then Cancel
> I'd like this on A5
= Paper [pop-up]
> I'd like this on A5
done chose "A5" in "Paper"
now Paper | = A5
= OK

## Postbox | New Message
toolbar button | Send
toolbar button | Attach
toolbar menu | Font | Helvetica
content field | To: |  | !
content field | Cc:
content field | Subject:
content field | Message
menu File | New Message, Save, Close, Print…
menu Edit | Undo -, Copy, Paste, Find
menu Message | Send, Reply -, Forward -
> email Ines and tell her I'll bring the cake
before | write to Tom that I'm late | pressed "File > New Message", wrote "Tom" in "To:", wrote "I'm late" in "Message", pressed "Send"
done pressed "File > New Message"
= To: [field]
with Ines
> email Ines and tell her I'll bring the cake
done pressed "File > New Message"
done wrote "Ines" in "To:"
now To: | = Ines
= Message [field]
with I'll bring the cake
> email Ines and tell her I'll bring the cake
done pressed "File > New Message"
done wrote "Ines" in "To:"
done wrote "I'll bring the cake" in "Message"
now To: | = Ines
now Message | = I'll bring the cake
= Send
> write to Ines for me, say I'll bring the cake, and leave it there so I can read it first
done pressed "File > New Message"
done wrote "Ines" in "To:"
done wrote "I'll bring the cake" in "Message"
now To: | = Ines
now Message | = I'll bring the cake
= all done

## Murmur | Priya
sidebar row | Priya |  | *
sidebar row | Tennis group
content text | Message | Running ten minutes late, order me a soup | !
content button | Add a picture
content button | Send
menu File | New Chat
menu Edit | Undo, Copy, Paste, Select All
> okay, that can go out
= Send
on nothing
> and tell her the tram broke down
= type
with the tram broke down
where at the end of the text

## Dropline | Ready to send
content button | Add Files…
content button | Remove |  | -
content button | Send |  | -
content row | invoice.pdf, 120 KB |  |  | Files
content row | contract.pdf, 2 MB |  |  | Files
content row | holiday.mov, 1.2 GB |  |  | Files
menu File | Add Files…, Remove from List -
menu Edit | Undo, Select All
menu View | Show History
> send the contract
before | play the holiday film | opened "holiday.mov, 1.2 GB"
= Send
on contract.pdf, 2 MB
> click on the holiday film
= holiday.mov, 1.2 GB
with something else
> play the holiday film
= holiday.mov, 1.2 GB
with opened or played

## Dropline | Ready to send
content button | Add Files…
content button | Remove
content button | Send
content row | invoice.pdf, 120 KB |  |  | Files
content row | contract.pdf, 2 MB |  | * | Files
content row | holiday.mov, 1.2 GB |  |  | Files
menu File | Add Files…, Remove from List
menu Edit | Undo, Select All
menu View | Show History
> send the contract
done pressed "contract.pdf, 2 MB"
= Send
on contract.pdf, 2 MB
> send the contract
done pressed "contract.pdf, 2 MB"
done pressed "Send"
= all done
"""#
