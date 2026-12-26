import QtQuick 2.0
import Sailfish.Silica 1.0
import org.nemomobile.notifications 1.0
import harbour.foilauth 1.0

import "harbour"

Item {
    id: thisItem

    property Page mainPage
    property var foilUi
    property var foilModel
    property var disabledItems: []

    readonly property bool _isLandscape: mainPage && mainPage.isLandscape

    property string searchText
    readonly property var _searchWords: _normalize(searchText).split(/\s+/).filter(function(w) { return w.length > 0 })
    readonly property bool _searching: _searchWords.length > 0

    function _normalize(text) {
        // String.normalize() is missing from Qt 5.6
        return String(text || "").toLowerCase()
            .replace(/[\u00e0-\u00e5]/g, "a").replace(/\u00e7/g, "c")
            .replace(/[\u00e8-\u00eb]/g, "e").replace(/[\u00ec-\u00ef]/g, "i")
            .replace(/\u00f1/g, "n").replace(/[\u00f2-\u00f6]/g, "o")
            .replace(/[\u00f9-\u00fc]/g, "u")
    }

    function _matches(label, issuer, words) {
        var s = _normalize(label) + " " + _normalize(issuer)
        for (var i = 0; i < words.length; i++) {
            if (s.indexOf(words[i]) < 0) {
                return false
            }
        }
        return true
    }

    // 400 ms is the pulley menu bounce-back duration
    Behavior on opacity { FadeAnimation { duration: 400 } }

    Loader {
        id: buzzLoader

        active: false
        source: Qt.resolvedUrl("Buzz.qml")
    }

    function _buzz() {
        // Load buzzer on demand
        buzzLoader.active = true
        if (buzzLoader.item) {
            buzzLoader.item.play()
        }
    }

    SilicaListView {
        id: tokenList

        anchors.fill: parent
        currentIndex: -1 // Keep focus in the search field

        model: HarbourOrganizeListModel {
            id: listModel

            sourceModel: foilModel
        }

        Notification {
            id: clipboardNotification

            //: Pop-up notification
            //% "Password copied to clipboard"
            previewBody: qsTrId("foilauth-notification-copied_to_clipboard")
            expireTimeout: 2000
            Component.onCompleted: {
                if ("icon" in clipboardNotification) {
                    clipboardNotification.icon = "icon-s-clipboard"
                }
            }
        }

        Component.onCompleted: {
            SailOTP.importedTokens = FoilAuthSettings.sailotpImportedTokens
            var n = SailOTP.fetchNewTokens(FoilAuthModel)
            if (n > 0) {
                var dialog = pageStack.push(Qt.resolvedUrl("ImportTokensDialog.qml"), {
                    "allowedOrientations": mainPage.allowedOrientations,
                    "firstTime": !FoilAuthSettings.sailotpImportDone,
                    "count": n
                })
                if (dialog) {
                    dialog.accepted.connect(function() {
                        FoilAuthSettings.sailotpImportDone = true
                        FoilAuthSettings.sailotpImportedTokens = SailOTP.importedTokens
                        SailOTP.importTokens(FoilAuthModel)
                    })
                    dialog.rejected.connect(function() {
                        FoilAuthSettings.sailotpImportDone = true
                        FoilAuthSettings.sailotpImportedTokens = SailOTP.importedTokens
                        SailOTP.dropTokens()
                    })
                }
            }
        }

        Component {
            id: remorsePopupComponent

            RemorsePopup { }
        }

        Component {
            id: editAuthTokenDialogComponent

            EditAuthTokenDialog {
                allowedOrientations: mainPage.allowedOrientations
            }
        }

        PullDownMenu {
            id: pullDownMenu

            property var _deferredAction: null

            onActiveChanged: {
                if (!active && _deferredAction) {
                    var action = _deferredAction
                    _deferredAction = null
                    action()
                }
            }

            MenuItem {
                //: Pulley menu item, changes Foil password
                //% "Change password"
                text: qsTrId("foilauth-menu-change_foil_password")
                onClicked: pageStack.push(Qt.resolvedUrl("foil-ui/FoilUiChangePasswordPage.qml"), {
                    mainPage: mainPage,
                    foilUi: thisItem.foilUi,
                    foilModel: thisItem.foilModel,
                    //: Password change prompt
                    //% "Please enter the current and the new password"
                    promptText: qsTrId("foilauth-change_password_page-label-enter_passwords"),
                    //: Placeholder and label for the current password prompt
                    //% "Current password"
                    currentPasswordLabel: qsTrId("foilauth-change_password_page-text_field_label-current_password"),
                    //: Placeholder and label for the new password prompt
                    //% "New password"
                    newPasswordLabel: qsTrId("foilauth-change_password_page-text_field_label-new_password"),
                    //: Button label
                    //% "Change password"
                    buttonText: qsTrId("foilauth-change_password_page-button-change_password")
                })
            }
            MenuItem {
                //: Pulley menu item, locks the secrets
                //% "Lock"
                text: qsTrId("foilauth-menu-lock")
                visible: mainPage.isPortrait // Max 4 items in landscape
                onClicked: {
                    thisItem.opacity = 0 // with a 400 ms animation
                    pullDownMenu._deferredAction = action
                }
                function action() {
                    foilModel.lock(false)
                }
            }
            MenuItem {
                //: Pulley menu item, opens organize page
                //% "Organize"
                text: qsTrId("foilauth-menu-organize")
                visible: foilModel.count > 0
                onClicked: {
                    pageStack.push(Qt.resolvedUrl("OrganizePage.qml"), {
                        allowedOrientations: mainPage.allowedOrientations,
                        foilModel: mainPage.foilModel
                    })
                }
            }
            MenuItem {
                //: Pulley menu item, opens selection page
                //% "Select"
                text: qsTrId("foilauth-menu-select_tokens")
                visible: foilModel.count > 0
                onClicked: {
                    disabledItems = []
                    var selectPage = pageStack.push(Qt.resolvedUrl("SelectPage.qml"), {
                        allowedOrientations: mainPage.allowedOrientations,
                        foilModel: mainPage.foilModel
                    })
                    selectPage.deleteRows.connect(function(rows) {
                        disabledItems = foilModel.getIdsAt(rows)
                        pageStack.pop()
                        if (disabledItems.length > 0) {
                            var remorsePopup = remorsePopupComponent.createObject(mainPage)
                            remorsePopup.canceled.connect(function() {
                                disabledItems = []
                                remorsePopup.destroy()
                            })
                            remorsePopup.triggered.connect(function() {
                                // disabledItems will be updated when the remove animation
                                // gets completed so that the item keeps looking disabled
                                // during removal
                                foilModel.deleteTokens(disabledItems)
                                remorsePopup.destroy()
                            })
                            remorsePopup.execute((disabledItems.length === 1) ?
                                //: Remorse popup text (single token selected)
                                //% "Deleting selected token"
                                qsTrId("foilauth-remorse-deleting_selected_token") :
                                //: Remorse popup text (multiple tokens selected)
                                //% "Deleting selected tokens"
                                qsTrId("foilauth-remorse-deleting_selected_tokens"))
                        }
                    })
                }
            }
            MenuItem {
                //: Pulley menu item, creates a new authentication token
                //% "Add token"
                text: qsTrId("foilauth-menu-new_auth_token")
                onClicked: {
                    var page = pageStack.push("ScanPage.qml", {
                        "allowedOrientations": mainPage.allowedOrientations
                    })

                    page.skip.connect(function() {
                        pageStack.replace(editAuthTokenDialogComponent, {
                            //% "Add token"
                            "dialogTitle": qsTrId("foilauth-add_token-title")
                        }).tokenAccepted.connect(function(dialog) {
                            FoilAuthModel.addToken(dialog.type, dialog.secret, dialog.label, dialog.issuer,
                                dialog.digits, dialog.counter, dialog.timeshift, dialog.algorithm)
                        })
                    })
                    page.tokenDetected.connect(function(token) {
                        pageStack.replace(editAuthTokenDialogComponent, {
                            //: Dialog title
                            //% "Add token"
                            "dialogTitle": qsTrId("foilauth-add_token-title"),
                            "type": token.type,
                            "label": token.label,
                            "issuer": token.issuer,
                            "secret": token.secret,
                            "digits": token.digits,
                            "counter": token.counter,
                            "timeshift": token.timeshift,
                            "algorithm": token.algorithm
                        }).tokenAccepted.connect(function(dialog) {
                            FoilAuthModel.addToken(dialog.type, dialog.secret, dialog.label, dialog.issuer,
                                dialog.digits, dialog.counter, dialog.timeshift, dialog.algorithm)
                        })
                    })
                    page.tokensDetected.connect(function(model) {
                        pageStack.replace(Qt.resolvedUrl("SelectTokensPage.qml"), {
                            "allowedOrientations": mainPage.allowedOrientations,
                            "tokens": model.getTokens()
                        }).tokensAccepted.connect(FoilAuthModel.addTokens)
                    })
                }
            }
        }

        header: Column {
            width: tokenList.width

            PageHeader {
                id: header

                //: Application title
                //% "Foil Auth"
                title: qsTrId("foilauth-app_name")
                leftMargin: 0

                CountdownBar {
                    x: header.extraContent.x + Theme.horizontalPageMargin
                    width: header.extraContent.width - Theme.horizontalPageMargin - header.rightMargin
                    anchors.verticalCenter: '_titleItem' in header ? header._titleItem.verticalCenter : header.extraContent.verticalCenter
                    minimumValue: 0
                    maximumValue: foilModel.period
                    value: foilModel.timeLeft
                    text: formatTimeLeft(foilModel.timeLeft)
                    visible: opacity > 0
                    opacity: foilModel.timerActive ? 1 : 0

                    Behavior on opacity { FadeAnimation { } }
                    Behavior on value {
                        enabled: foilModel.timerActive && Qt.application.active
                        NumberAnimation { duration: 500 }
                    }

                    function formatTimeLeft(t) {
                        var min = Math.floor(t / 60)
                        var sec = t % 60
                        return (sec < 10 ? "%1:0%2" : "%1:%2").arg(min).arg(sec)
                    }
                }
            }

            SearchField {
                id: searchField

                width: parent.width
                visible: foilModel.count > 0
                //: Search field placeholder
                //% "Search"
                placeholderText: qsTrId("foilauth-search-placeholder")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                onTextChanged: thisItem.searchText = text

                EnterKey.iconSource: "image://theme/icon-m-enter-close"
                EnterKey.onClicked: focus = false
            }
        }

        delegate: ListItem {
            id: listItem

            readonly property int modelIndex: index
            readonly property string tokenId: model.modelId
            readonly property bool _hidden: _searching ?
                (model.groupHeader || !_matches(model.label, model.issuer, _searchWords)) :
                (!model.groupHeader && model.hidden)

            showMenuOnPressAndHold: !model.groupHeader
            enabled: !disabledItems || !disabledItems.length || disabledItems.indexOf(tokenId) < 0
            contentHeight: _hidden ? 0 : Theme.itemSizeSmall
            clip: contentHeight < implicitHeight
            visible: height > 0

            Behavior on contentHeight {
                enabled: !listItem.menuOpen && !_searching
                SmoothedAnimation { duration: 200 }
            }

            menu: Component {
                ContextMenu {
                    MenuItem {
                        //: Context menu item (copy password to clipboard)
                        //% "Copy password"
                        text: qsTrId("foilauth-menu-copy_password")
                        onClicked: Clipboard.text = model.currentPassword
                    }
                    MenuItem {
                        //: Context menu item
                        //% "Show QR code"
                        text: qsTrId("foilauth-menu-show_qr_code")
                        onClicked: {
                            pageStack.push(Qt.resolvedUrl("QRCodePage.qml"), {
                                allowedOrientations: mainPage.allowedOrientations,
                                label: model.label,
                                issuer: model.issuer,
                                uri: FoilAuth.toUri(model.type, model.secret, model.label, model.issuer,
                                    model.digits, model.counter, model.timeshift, model.algorithm)
                            })
                        }
                    }
                    MenuItem {
                        //: Generic menu item
                        //% "Edit"
                        text: qsTrId("foilauth-menu-edit")
                        onClicked: {
                            var item  = listItem
                            pageStack.push(editAuthTokenDialogComponent, {
                                //: Dialog title
                                //% "Edit token"
                                "dialogTitle": qsTrId("foilauth-edit_token-title"),
                                "showQrCode": true,
                                "type": model.type,
                                "label": model.label,
                                "secret": model.secret,
                                "issuer": model.issuer,
                                "algorithm": model.algorithm,
                                "digits": model.digits,
                                "counter": model.counter,
                                "timeshift": model.timeshift
                            }).tokenAccepted.connect(function(dialog) {
                                item.updateToken(dialog)
                            })
                        }
                    }
                    MenuItem {
                        //: Generic menu item
                        //% "Delete"
                        text: qsTrId("foilauth-menu-delete")
                        onClicked: {
                            var model = foilModel
                            var tokenId = listItem.tokenId
                            //: Remorse popup text
                            //% "Deleting"
                            remorseAction(qsTrId("foilauth-menu-delete_remorse"), function() {
                                model.deleteToken(tokenId)
                            })
                        }
                    }
                }
            }

            Loader {
                active: !model.groupHeader
                width: listItem.width
                height: listItem.contentHeight
                sourceComponent: Component {
                    TokenListItem {
                        id: tokenListItem

                        property int copyCurrentPassword

                        description: model.label
                        prevPassword: model.prevPassword
                        currentPassword: model.currentPassword
                        nextPassword: model.nextPassword
                        favorite: model.favorite
                        hotp: model.type === FoilAuth.TypeHOTP
                        hotpMinus: model.counter > 0
                        landscape: _isLandscape
                        selected: listItem.down
                        enabled: listItem.enabled
                        opacity: listItem._hidden ? 0 : enabled ? 1 : 0.2

                        onFavoriteToggled: model.favorite = !model.favorite
                        onIncrementCounter: {
                            copyCurrentPassword++
                            model.counter++
                            _buzz()
                        }
                        onDecrementCounter: {
                            copyCurrentPassword++
                            model.counter--
                            _buzz()
                        }

                        // currentPassword is updated asynchronously
                        Connections {
                            target: (tokenListItem.copyCurrentPassword > 0) ? tokenListItem : null
                            onCurrentPasswordChanged: {
                                listItem.copyPassword()
                                tokenListItem.copyCurrentPassword--
                            }
                        }

                        Behavior on color { ColorAnimation { duration: 150 } }
                        Behavior on opacity { FadeAnimation { duration: 200 } }
                    }
                }
            }

            Loader {
                active: model.groupHeader
                width: listItem.width
                height: listItem.contentHeight
                sourceComponent: Component {
                    GroupHeader {
                        title: model.label
                        expanded: !model.hidden
                    }
                }
            }

            function copyPassword() {
                Clipboard.text = model.currentPassword
                clipboardNotification.publish()
            }

            function updateToken(token) {
                model.type = token.type
                model.issuer = token.issuer
                model.secret = token.secret
                model.label = token.label
                model.algorithm = token.algorithm
                model.digits = token.digits
                model.counter = token.counter
                model.timeshift = token.timeshift
            }

            onClicked: {
                if (model.groupHeader) {
                    model.hidden = !model.hidden
                } else {
                    copyPassword()
                }
            }

            ListView.onAdd: AddAnimation { target: listItem }
            ListView.onRemove: RemoveAnimation {
                target: listItem
                onRunningChanged: {
                    if (!running) {
                        disabledItems = FoilAuth.stringListRemove(disabledItems, tokenId)
                    }
                }
            }
        }

        VerticalScrollDecorator { }

        ViewPlaceholder {
            enabled: foilModel.count === 0
            //: Placeholder text
            //% "You do not have any encrypted tokens"
            text: qsTrId("foilauth-password_list-placeholder")
        }

        ViewPlaceholder {
            enabled: _searching && tokenList.headerItem && tokenList.contentHeight <= tokenList.headerItem.height + 1
            //: Placeholder text
            //% "No matching tokens"
            text: qsTrId("foilauth-search-no_matches")
        }
    }
}
