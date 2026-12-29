#pragma once

// Main thread. 0 disables, 1 selects Control-Option-I, 2 Control-Option-Space.
// Failure leaves the previously active shortcut registered.
int INSetShortcut(int choice);
void INShortcutsStop(void);

// Implemented by the panel host.
void INShortcutFired(void);
