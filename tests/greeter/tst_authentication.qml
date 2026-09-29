// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtTest
import "../../build/shell/contents/lockscreen" as Theme

Item {
    width: 1280; height: 800
    QtObject {
        id: backend
        property bool unlocked: false
        property bool hadPrompt: true
        property string prompt: ""
        property string promptForSecret: ""
        property string infoMessage: ""
        property string errorMessage: ""
        property int starts: 0
        property int responses: 0
        property bool acceptResponse: false
        signal failed(int kind, var authenticator)
        signal succeeded()
        signal noninteractiveError(int kind, var authenticator)
        function startAuthenticating() { ++starts; promptForSecret = ""; promptForSecret = "Password"; }
        function respond(value) {
            ++responses;
            if (acceptResponse) { unlocked = true; succeeded(); }
            else failed(0, backend);
        }
    }
    Component { id: greeterComponent; Theme.HorizonGreeter { width: 1280; height: 800; authentication: backend; failureDelay: 60 } }
    TestCase {
        id: test
        name: "HorizonAuthentication"
        when: windowShown
        property var greeter
        SignalSpy { id: ready; target: test.greeter; signalName: "unlockReady" }
        function typeText(value) { for (const character of value) keyClick(character.toUpperCase().charCodeAt(0)); }
        function init() {
            backend.unlocked = false; backend.hadPrompt = true; backend.starts = 0;
            backend.responses = 0; backend.acceptResponse = false;
            greeter = createTemporaryObject(greeterComponent, parent);
            verify(greeter !== null);
            greeter.focusPassword();
            ready.clear();
        }
        function test_failure_never_unlocks() {
            typeText("incorrect");
            greeter.submit();
            compare(backend.responses, 1);
            compare(greeter.passwordField.text, "");
            compare(ready.count, 0);
            verify(greeter.message.length > 0);
            tryCompare(backend, "starts", 2);
            compare(ready.count, 0);
        }
        function test_spurious_success_is_ignored() {
            backend.succeeded();
            wait(240);
            compare(ready.count, 0);
            verify(!greeter.exiting);
        }
        function test_success_clears_secret_then_exits() {
            backend.acceptResponse = true;
            typeText("test-response");
            greeter.submit();
            compare(greeter.passwordField.text, "");
            compare(ready.count, 0);
            tryCompare(ready, "count", 1);
        }
        function test_noninteractive_success_requires_confirmation() {
            backend.hadPrompt = false;
            backend.unlocked = true;
            backend.succeeded();
            verify(greeter.confirmUnlock);
            wait(240);
            compare(ready.count, 0);
            greeter.submit();
            tryCompare(ready, "count", 1);
        }
        function test_secret_sync_and_clear() {
            const second = createTemporaryObject(greeterComponent, parent);
            verify(second !== null);
            greeter.focusPassword();
            typeText("shared-test");
            compare(second.passwordField.text, "shared-test");
            second.clearSecret();
            compare(greeter.passwordField.text, "");
        }
    }
}
