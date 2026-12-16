<!-- coderabbit-ai-generated:v1 -->

# iOS multiplayer and SMS Launcher on PC

The iOS launcher can host or join a direct multiplayer game with up to eight players. Each player needs their own compatible game image.

## Match the game build

The engine normally accepts only the same game build. This iOS port pins `sms-pc-port` commit `ef70f022fcba0cbbadc83ed24e375c379874c768`; a newer default PC game build will be refused. In SMS Launcher on PC, open **Settings → Manage → Game source**, enter that commit as the game branch, tag or commit, choose **Use this source**, and let the launcher build it. Leave the decomp override empty and use the same Eclipse setting as the iOS port (off). Changing the PC game source may require a rebuild.

## Connect

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:c4ee2423a96f8d1f179dcf0c93f63b4af081fc71c6f05227cd751c7d34a478d0 -->

1. On iOS, open **Settings → Multiplayer**. Pick **Host** or **Join**, enter an optional player name and the UDP port, and tap **Done**. In Join mode, enter the PC launcher's room code, its 12-character invite code, or the host's IP address. An address or invite containing a port overrides the port field.

<!-- /coderabbit-ai-generated:v1 -->
2. Start the host first. The host uses their normal save; guests use a separate local save directory.
3. Share the host's local IP address on the same network. For an internet connection, use the public IP address or the PC launcher's invite code and forward the host's UDP port on their router. Some networks cannot accept forwarded connections.
4. The guest chooses **Play**. Allow local network access when iOS asks. Quit and reopen the app to change multiplayer settings.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:e59c534975645cdda433f3fdbc02903135e9de7660a6b490ae333f3af79293bf -->

iOS can join a PC launcher's six-character room code through the room server's WebSocket relay. An iOS host currently shares a direct address; it does not create room codes. Six-character hostnames are interpreted as room codes, as in the PC launcher; append `:port` to use a direct hostname.

<!-- /coderabbit-ai-generated:v1 -->

Multiplayer gameplay, cross-platform compatibility, and local network permission prompts have not yet been verified on an iPhone or iPad. The macOS game build and a two-device gameplay test are still required.
