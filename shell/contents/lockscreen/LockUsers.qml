// SPDX-License-Identifier: GPL-2.0-or-later
pragma ComponentBehavior: Bound
import QtQuick
import org.kde.plasma.private.sessions
import org.kde.plasma.workspace.dbus as DBus

// The lock screen's users: every account AccountsService lists for a login
// window, the locked one first, each with the virtual terminal of its running
// session, if it has one. The lock screen loads this through a Loader, so a
// missing module or service leaves the greeter with its single user.
Item {
    id: directory
    // The locked user, as KScreenLocker names them: full name, else login.
    required property string lockedName
    property string lockedIcon: ""
    // Objects with `name`, `realName`, `icon`, `current` and `vt`.
    property var users: []
    property var accounts: []

    SessionsModel { id: sessionsModel }
    SessionManagement { id: sessionManagement }

    // Running sessions by login name: their terminals.
    property var running: ({})
    Instantiator {
        id: sessionRows
        model: sessionsModel
        delegate: QtObject {
            required property var model
            readonly property string login: model.name || ""
            readonly property int vt: model.vtNumber || 0
        }
        onObjectAdded: directory.collect()
        onObjectRemoved: directory.collect()
    }
    function collect(): void {
        const map = {};
        for (let i = 0; i < sessionRows.count; ++i) {
            const entry = sessionRows.objectAt(i);
            if (entry && entry.login && entry.vt > 0) map[entry.login] = entry.vt;
        }
        running = map;
        merge();
    }

    function merge(): void {
        const list = [];
        let locked = null;
        for (const account of accounts) {
            const user = {
                name: account.name,
                realName: account.realName,
                icon: account.icon,
                current: account.name === lockedName || (account.realName.length > 0 && account.realName === lockedName),
                vt: running[account.name] || 0
            };
            if (user.current && !locked) { locked = user; continue; }
            user.current = false;
            list.push(user);
        }
        list.sort((a, b) => (a.realName || a.name).localeCompare(b.realName || b.name));
        if (!locked) locked = { name: lockedName, realName: lockedName, icon: lockedIcon, current: true, vt: 0 };
        if (lockedIcon.length > 0) locked.icon = lockedIcon;
        users = [locked].concat(list);
    }

    // A running session's terminal, else the display manager's login window.
    function switchTo(user: var): void {
        if (user.vt > 0) sessionsModel.switchUser(user.vt);
        else sessionManagement.switchUser();
    }

    readonly property string service: "org.freedesktop.Accounts"
    function load(): void {
        DBus.SystemBus.asyncCall({ service: service, path: "/org/freedesktop/Accounts", iface: "org.freedesktop.Accounts", member: "ListCachedUsers", arguments: [] }, reply => {
            const paths = (reply.value ?? reply) || [];
            const found = [];
            let pending = paths.length;
            if (pending === 0) return;
            for (const path of paths) {
                DBus.SystemBus.asyncCall({ service: service, path: String(path), iface: "org.freedesktop.DBus.Properties", member: "GetAll", arguments: [new DBus.string("org.freedesktop.Accounts.User")] }, props => {
                    const values = props.value ?? props;
                    if (values && !values.SystemAccount && !values.Locked && values.UserName)
                        found.push({ name: String(values.UserName), realName: String(values.RealName || ""), icon: String(values.IconFile || "") });
                    if (--pending === 0) { directory.accounts = found; directory.merge(); }
                }, () => {
                    if (--pending === 0) { directory.accounts = found; directory.merge(); }
                });
            }
        }, () => {});
    }
    Component.onCompleted: { merge(); load(); }
}
