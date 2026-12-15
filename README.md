# Cove

Gather files from several Finder windows, add a link and a note, then drag everything to its destination in one pass. Cove keeps named shelves in a floating panel so you can return to a project after closing the source folders.

**[Download Cove.dmg](https://github.com/gunnerkim97/Cove/releases/latest/download/Cove.dmg)** or browse [releases](https://github.com/gunnerkim97/Cove/releases/latest). [한국어 빠른 시작](#한국어-빠른-시작)

The universal app runs on **macOS 14 or later** on Apple silicon and Intel Macs. It is ad hoc signed and not notarized by Apple. macOS may restrict opening a downloaded copy. You can also [build from source](#build-from-source).

![Cove’s floating shelf showing a collection of items and the transfer controls](docs/preview.png)

## Quick start

Open the disk image, drag **Cove.app** into Applications and launch it there.

1. Click the tray icon in the menu bar or press **⌃⇧D** (Control–Shift–D) to show or hide the shelf. Right-click the icon for options. If the shortcut is busy, use the icon.
2. Drop files or folders onto the panel or tray icon. You can also shake a Finder drag briefly from side to side to summon the shelf. Disable that gesture in the gear menu. Finder’s **Open With** and **Services → Gather on Cove Shelf** are also available where enabled.
3. Choose **Add** to browse, paste an image, link or text, or write a new note. Cove ignores duplicates on the same shelf.
4. Select the rows you want, then drag one of them into another app. The teal handle shows how many items it will send. Drag the handle to transfer that set or click it to copy files. Hold a large folder until the drag starts.
5. Choose **Export** to save a permanent folder or ZIP. **Name outgoing copies** adds a numbered prefix in shelf order without changing extensions. **Restore original names** resets those names. Existing destinations get numbered alternatives.

**Check the item count before transferring.** With nothing selected, the handle and Export use the entire shelf.

## 한국어 빠른 시작

**Cove.app**을 응용 프로그램 폴더로 옮겨 실행하고 톱니바퀴 메뉴에서 **한국어**를 선택하세요.

1. **⌃⇧D** 또는 메뉴 막대의 트레이 아이콘으로 선반을 여세요. 여러 Finder 창에서 파일과 폴더를 끌어다 놓습니다.
2. **추가**로 메모나 링크를 담을 수 있습니다. 전송할 항목을 선택하고 청록색 손잡이의 개수를 확인하세요. 선택한 항목이 없으면 선반 전체를 보냅니다.
3. 손잡이를 다른 앱으로 끌어 복사본을 보내세요. 계속 보관하려면 **내보내기**에서 **⌘E**로 폴더를, **⌥⌘E**로 ZIP을 저장하세요.

선반 기록과 추가한 메모, 이미지 등은 암호화하지 않고 저장합니다. 임시 복사본은 다음 실행 때 정리되므로 전송을 마치고 수정한 파일을 다른 곳에 저장한 뒤 앱을 다시 여세요. 선반을 비워도 원본 파일은 그대로 남습니다.

## Organize a project

Use the position button to dock left or right. Drag the title away from the edge to float again. The plus button next to the tabs creates a shelf. The adjacent menu lists all shelves. Right-click a row to move items between shelves, copy a note or URL as text, or reveal the original. If an original moved, choose **Locate missing file** and select its new location.

The gear menu includes keyboard help, English and 한국어, temporary copy cleanup and **Quit Cove**. Some system and storage errors appear in English.

## Keyboard

| Shortcut | Action |
| --- | --- |
| ⌃⇧D | Toggle Cove from another app |
| ⌘O, ⌘V | Choose files or paste into the shelf |
| ⌘N, ⌘1–9 | Create a shelf or open the corresponding tab |
| ↑ ↓, ⇧↑ ↓, ⌘A | Navigate, extend a range or select all |
| ⌘-click, ⇧-click | Toggle an item or select a range |
| Space, Return | Preview with Quick Look. Pasted links display as addresses. Use arrows to browse, Space or Escape to close |
| ⌘C, ⌥⌘O | Copy files or choose an app to open temporary copies |
| ⌘E, ⌥⌘E | Export a folder or ZIP |
| Delete, ⌘Z | Remove selected items or undo one removal, move, clear or shelf deletion before the next edit or quit |
| Escape, ⌘W | Cancel a prompt, clear selection or hide the panel. ⌘W hides the shelf directly |

## Access, storage and limits

- Use the file chooser, a Finder drag or Services to grant access to the files you want to gather. Cove reads clipboard contents on an explicit paste. It skips batches marked private or transient. Sensitive unmarked content can still be saved.
- For offline work, choose files and folders already stored on your Mac. Opening, previewing or copying a cloud placeholder may trigger a download from its provider.
- Files and folders stay at their original paths. The shelf references them, so later changes to a source are reflected in the next transfer. Clearing a shelf leaves originals untouched.
- Cove saves an unencrypted index and managed text, link and image files in the private folder `~/Library/Application Support/Cove/Shelves`. Treat it as personal data. Keep separate backups of important material.
- Drag, copy and **Open copies with** create independent temporary files in `Drag Copies`. **Finish pending transfers and save edits elsewhere before clearing temporary copies or relaunching Cove.** The next launch cleans up these files. Exports are retained in the folder you choose. If you try to quit during preparation, export or cleanup, wait for it to finish and quit again.
- Cove supports 100 shelves. The Finder service accepts up to 500 local items at a time. Text clips can contain up to 2 MiB, PNG images up to 64 MiB. Web links use HTTP or HTTPS without embedded credentials. Unsafe links and special files can prevent folder transfers. ZIP exports use the system `ditto` tool and include the enclosing folder.

## Build from source

Use a logged-in Mac with Python 3.9+ and recent Xcode Command Line Tools, including the Swift compiler and macOS SDK. Choose one command from the repository root.

```sh
python3 -B build.py
python3 -B build.py test
python3 -B build.py dmg
```

Each command builds `build/Cove.app`. The `test` option also runs the app’s isolated tests. The `dmg` option builds and tests the app, then creates `build/Cove.dmg` and its SHA-256 checksum file.

The tests use synthetic pasteboard items and offscreen views to exercise row clicks, selection, drag payloads, shelf moves, undo, file relinking, quit protection and panel placement. Verify actual Finder transfers, Services, Quick Look, global shortcuts and the shared clipboard separately with disposable files.

## License

Cove is available under the [MIT License](LICENSE).
