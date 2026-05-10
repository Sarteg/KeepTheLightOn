APP_NAME  = Klo
BUILD_DIR = .build/release
APP_BUNDLE = $(APP_NAME).app
BINARY    = $(BUILD_DIR)/$(APP_NAME)
INSTALL_DIR = /Applications
LAUNCHAGENT = ~/Library/LaunchAgents/com.klo.app.plist

.PHONY: build run install uninstall clean install-login uninstall-login

build:
	swift build -c release
	rm -rf $(APP_BUNDLE)
	mkdir -p $(APP_BUNDLE)/Contents/MacOS
	mkdir -p $(APP_BUNDLE)/Contents/Resources
	cp $(BINARY) $(APP_BUNDLE)/Contents/MacOS/$(APP_NAME)
	cp Info.plist $(APP_BUNDLE)/Contents/Info.plist
	codesign -s - --force --deep $(APP_BUNDLE)

run: build
	open $(APP_BUNDLE)

install: build
	cp -R $(APP_BUNDLE) $(INSTALL_DIR)/
	xattr -rd com.apple.quarantine $(INSTALL_DIR)/$(APP_BUNDLE) 2>/dev/null || true

uninstall:
	rm -rf $(INSTALL_DIR)/$(APP_BUNDLE)

clean:
	rm -rf .build $(APP_BUNDLE)

install-login: install
	@printf '<?xml version="1.0" encoding="UTF-8"?>\n\
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n\
<plist version="1.0">\n\
<dict>\n\
    <key>Label</key>\n\
    <string>com.klo.app</string>\n\
    <key>ProgramArguments</key>\n\
    <array>\n\
        <string>/Applications/Klo.app/Contents/MacOS/Klo</string>\n\
    </array>\n\
    <key>RunAtLoad</key>\n\
    <true/>\n\
    <key>KeepAlive</key>\n\
    <false/>\n\
</dict>\n\
</plist>\n' > $(LAUNCHAGENT)
	launchctl load $(LAUNCHAGENT)
	@echo "Klo will now launch at login."

uninstall-login:
	launchctl unload $(LAUNCHAGENT) 2>/dev/null || true
	rm -f $(LAUNCHAGENT)
	@echo "Klo login item removed."
