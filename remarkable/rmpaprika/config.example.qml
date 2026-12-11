// Settings for rMPaprika. Lives on the reMarkable at
//   /home/root/.config/rmpaprika/config.qml
// url:   the rMPaprika Server's address, without a slash at the end
// token: RMPAPRIKA_API_TOKEN from the server's .env on your server
// tickedLast, scrolling: optional starting values for the two choices on the app's settings
//             screen (ticked grocery items go to the bottom; long lists scroll instead of pages).
//             Once a choice is made in the app and the reMarkable can store it, the stored one wins.
import QtQuick 2.5

QtObject {
    property string url: "https://rmpaprika.example.com"
    property string token: "paste-the-token-here"
    property bool tickedLast: false
    property bool scrolling: false
}
