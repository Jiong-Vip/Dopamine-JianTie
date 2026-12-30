#import <Foundation/Foundation.h>

// Installs the scoped paste-prompt auto-allow hook (SpringBoard only).
void JTInstallPastePromptHook(void);

// Bracket JianTie's own pasteboard reads. While a read is active, the
// first iOS "allow paste" prompt it triggers is auto-allowed; prompts
// from any other read are left untouched.
void JTBeginPasteRead(void);
void JTEndPasteRead(void);

// Remember the changeCount produced by JianTie's own pasteboard writes
// (entry tap, diagnostic log) so the poller skips reading them back.
void JTNoteSelfPasteboardWrite(NSInteger changeCount);
BOOL JTIsSelfPasteboardWrite(NSInteger changeCount);

// Simulate Cmd+V via IOHID so the frontmost app pastes into its
// focused text field after the panel closes.
void JTSendPasteKeystroke(void);
