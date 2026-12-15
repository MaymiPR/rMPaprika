// Settings for rMPaprika. Lives on the reMarkable at
//   /home/root/.config/rmpaprika/config.qml
// The Paprika page of rmfakecloud-rs writes this file for you (Download config.qml).
// url:   the address of your rmfakecloud-rs followed by /paprika, without a slash at the end
// token: the token that page made for the app
// tickedLast, scrolling: optional starting values for the two choices on the app's settings
//             screen (ticked grocery items go to the bottom; long lists scroll instead of pages).
//             Once a choice is made in the app and the reMarkable can store it, the stored one wins.
import QtQuick 2.5

QtObject {
    property string url: "https://cloud.example.com/paprika"
    property string token: "paste-the-token-here"
    property bool tickedLast: false
    property bool scrolling: false
}
