#ifndef TUI_H
#define TUI_H

/* Launch the htop-style interactive terminal UI to view live device status
 * and edit/save/apply config.ini (default ~/.config/logid-c/config.ini or cfg_path). */
int tui_run(const char *cfg_path);

#endif /* TUI_H */
