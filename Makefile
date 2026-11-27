update: link
	nix flake update
	nh os boot .
	git commit -m 'Update flake inputs' ./flake.lock
	nh clean all -K 30d --no-direnv

# voron2-bump: Klipper stack pins for the printer (machines/voron2/pins.json)
update-packages:
	nix-update --flake nixosConfigurations.killswitch.pkgs.csharp-language-server
	./pkgs/gnome-extension-mosaicwm/update.py
	./scripts/voron2-bump

switch: link
	nh os switch .

# Symlink dotfiles/ into $HOME (see scripts/link-home), and the Elite
# Dangerous bindings into its Proton prefix (no-op without the game).
link:
	./scripts/link-home
	cd elite-bindings && ./setup-symlink

.PHONY: update update-packages switch link
