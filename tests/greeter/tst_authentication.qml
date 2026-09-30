// SPDX-License-Identifier: GPL-2.0-or-later
import QtQuick
import QtTest
import "../../build/shell/contents/lockscreen" as Theme

Item {
    width: 1280; height: 800
    // KScreenLocker's PamAuthenticators, as far as the greeter can tell.
    QtObject {
        id: backend
        property bool unlocked: false
        property bool hadPrompt: true
        property string prompt: ""
        property string promptForSecret: "Password"
        property string infoMessage: ""
        property string errorMessage: ""
        property bool busy: false
        // AuthenticatorsState: 0 Idle, 1 Authenticating.
        property int state: 0
        // Set by the greeter process for the grace period after an idle lock.
        property bool graceLocked: false
        // Whether PAM waits in its conversation for a response.
        property bool conversation: false
        property bool asyncPrompt: false
        // PAM's failure delay, and when it ends.
        property int failDelay: 0
        property real retryAt: 0
        property int starts: 0
        property int responses: 0
        property int dropped: 0
        property int tooSoon: 0
        property bool acceptResponse: false
        signal failed(int kind, var authenticator)
        signal succeeded()
        signal noninteractiveError(int kind, var authenticator)
        signal loginFailedDelayStarted(int kind, var authenticator, int microseconds)
        function ask() { conversation = true; promptForSecretChanged(); }
        function fail() {
            conversation = false;
            retryAt = Date.now() + failDelay;
            loginFailedDelayStarted(0, backend, failDelay * 1000);
            state = 0;
            failed(0, backend);
        }
        function startAuthenticating() {
            if (state === 1 || graceLocked) return;
            state = 1;
            if (Date.now() < retryAt) { ++tooSoon; state = 0; failed(0, backend); return; }
            ++starts;
            if (asyncPrompt) Qt.callLater(ask);
            else ask();
        }
        function respond(value) {
            // Nothing listens for a response outside a conversation.
            if (!conversation) { ++dropped; return; }
            conversation = false;
            ++responses;
            if (acceptResponse) { unlocked = true; succeeded(); }
            else fail();
        }
        // What logind's PrepareForSleep does: the conversation ends in failure.
        function cancel() { if (conversation) fail(); }
    }
    Component {
        id: greeterComponent
        Theme.HorizonGreeter { width: 1280; height: 800; authentication: backend; failureDelay: 60; responseTimeout: 300 }
    }
    TestCase {
        id: test
        name: "HorizonAuthentication"
        when: windowShown
        property var greeter
        SignalSpy { id: ready; target: test.greeter; signalName: "unlockReady" }
        function typeText(value) { for (const character of value) keyClick(character.toUpperCase().charCodeAt(0)); }
        function load(graceLocked) {
            if (greeter) { greeter.destroy(); wait(0); }
            backend.unlocked = false; backend.hadPrompt = true; backend.state = 0; backend.conversation = false;
            backend.graceLocked = graceLocked; backend.asyncPrompt = false; backend.failDelay = 0; backend.retryAt = 0;
            backend.starts = 0; backend.responses = 0; backend.dropped = 0; backend.tooSoon = 0;
            backend.acceptResponse = false;
            greeter = createTemporaryObject(greeterComponent, parent);
            verify(greeter !== null);
            greeter.focusPassword();
            ready.clear();
        }
        function init() { load(false); }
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
        // After an idle lock, KScreenLocker drops the start on load and does
        // not restart once the grace period ends.
        function test_grace_start_ignored_then_activity_prompts() {
            load(true);
            compare(backend.starts, 0);
            backend.graceLocked = false;
            keyClick(Qt.Key_T);
            compare(backend.starts, 1);
            verify(greeter.promptOpen);
            backend.acceptResponse = true;
            typeText("est");
            greeter.submit();
            compare(backend.dropped, 0);
            compare(backend.responses, 1);
            tryCompare(ready, "count", 1);
        }
        function test_grace_end_starts_authentication() {
            load(true);
            greeter.startAuthentication();
            compare(backend.starts, 0);
            backend.graceLocked = false;
            greeter.startAuthentication();
            compare(backend.starts, 1);
            verify(greeter.promptOpen);
        }
        function test_submit_without_conversation_waits_for_prompt() {
            load(true);
            backend.asyncPrompt = true;
            backend.acceptResponse = true;
            typeText("test-response");
            backend.graceLocked = false;
            greeter.submit();
            verify(greeter.submitting);
            compare(greeter.passwordField.text, "");
            tryCompare(ready, "count", 1);
            compare(backend.starts, 1);
            compare(backend.responses, 1);
            compare(backend.dropped, 0);
        }
        function test_unanswered_submit_returns_the_field() {
            load(true);
            typeText("test-response");
            greeter.submit();
            verify(greeter.submitting);
            verify(!greeter.passwordField.enabled);
            tryCompare(greeter, "submitting", false, 2000);
            verify(greeter.passwordField.enabled);
            verify(greeter.message.length > 0);
            compare(greeter.passwordField.text, "");
            compare(backend.dropped, 0);
            compare(ready.count, 0);
        }
        function test_lost_response_returns_the_field() {
            backend.conversation = false;
            typeText("test-response");
            greeter.submit();
            compare(backend.dropped, 1);
            tryCompare(greeter, "submitting", false, 2000);
            verify(greeter.passwordField.enabled);
        }
        function test_sleep_cancel_restarts_quietly() {
            typeText("partial");
            backend.cancel();
            compare(backend.state, 0);
            compare(greeter.message, "");
            compare(greeter.passwordField.text, "partial");
            tryCompare(backend, "starts", 2);
            verify(greeter.promptOpen);
            backend.acceptResponse = true;
            greeter.submit();
            tryCompare(ready, "count", 1);
        }
        function test_retry_waits_for_pam_failure_delay() {
            backend.failDelay = 400;
            typeText("incorrect");
            greeter.submit();
            compare(backend.responses, 1);
            wait(200);
            mouseMove(greeter, 10, 10);
            mouseMove(greeter, 20, 20);
            greeter.startAuthentication();
            compare(backend.starts, 1);
            tryCompare(backend, "starts", 2, 2000);
            compare(backend.tooSoon, 0);
        }
    }
}
