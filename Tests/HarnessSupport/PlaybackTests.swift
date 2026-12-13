import CoreGraphics
import Foundation

// Harness checks for playback and windows: the controller, the queue, menus.
// Uses check(_:_:), spin, await_ and fetch from Helpers.swift, and the global mediaDir (the
// test media folder, from the command line) that harness.swift defines.
@MainActor func playbackTests() {
    videoWindowTests()
    titlePressTests()
}

// What turns a title in the list into a text box: the button held on it, or a click on the
// title of the one selected video with nothing after it.
private func titlePressTests() {
    typealias P = TitlePress
    check(P.afterHold(buttonDown: true, moved: 0, wasOnlySelection: false) == .edit,
          "title press: the button held still on any title opens the text box")
    check(P.afterHold(buttonDown: true, moved: 3.5, wasOnlySelection: false) == .edit,
          "title press: a hand's small movement while holding still counts as held")
    check(P.afterHold(buttonDown: true, moved: 9, wasOnlySelection: true) == .nothing,
          "title press: the button down and the pointer moved is a drag, not a rename")
    check(P.afterHold(buttonDown: false, moved: 0, wasOnlySelection: true) == .wait,
          "title press: a click on the selected video's title waits to see that nothing follows")
    check(P.afterHold(buttonDown: false, moved: 7, wasOnlySelection: true) == .wait,
          "title press: the pointer may move along the title after a click")
    check(P.afterHold(buttonDown: false, moved: 0, wasOnlySelection: false) == .nothing,
          "title press: a click on a title that wasn't selected only selects its row")
    check(P.pause(doubleClick: 0.5) > 0.5 && P.pause(doubleClick: 0.5) <= 1.0,
          "title press: the box opens within a second of the click, after a double-click could still come (\(P.pause(doubleClick: 0.5)) s)")
    check(P.pause(doubleClick: 2) > 2,
          "title press: a slow double-click setting is waited out (\(P.pause(doubleClick: 2)) s)")
    check(P.pause(doubleClick: 0.1) > P.holdSeconds,
          "title press: never before the held press has been ruled out (\(P.pause(doubleClick: 0.1)) s)")
}

// Where the Video window opens, and the size that fits its picture.
private func videoWindowTests() {
    let screen = CGRect(x: 0, y: 0, width: 2560, height: 1410)
    let video = CGSize(width: 602, height: 404), least = CGSize(width: 480, height: 298)
    func place(_ main: CGRect, on s: CGRect = screen, size: CGSize = video) -> CGRect {
        VideoWindowGeometry.place(size: size, minimum: least, over: main, on: s)
    }
    // The user's own arrangement on 2026-12-12, which they asked for as the first one: main
    // window 980 by 649 at (1126, 386), Video window 602 by 404 at (1025, 455).
    let theirs = CGRect(x: 1126, y: 386, width: 980, height: 649)
    let spot = place(theirs)
    check(spot == CGRect(x: 1025, y: 455, width: 602, height: 404),
          "video window: opens over the main window's lower left, 101 points out past its left edge and 69 up from its foot (\(spot))")
    check(spot.minY > theirs.minY + 60 && spot.maxY < theirs.maxY - 52 && spot.maxX < theirs.maxX - 420,
          "video window: clear of the playback bar and the toolbar, and of the details panel")
    let atLeftEdge = CGRect(x: 0, y: 300, width: 980, height: 746)
    let kept = place(atLeftEdge)
    check(kept.minX == 0 && kept.minY == 369 && kept.size == video,
          "video window: by a main window at the screen's left edge it stays on the screen (\(kept))")
    let hanging = CGRect(x: -400, y: -200, width: 980, height: 670)
    let onScreen = place(hanging)
    check(screen.contains(onScreen) && onScreen.size == video,
          "video window: by a main window hanging off the screen it still opens on the screen (\(onScreen))")
    let tiny = CGRect(x: 0, y: 0, width: 520, height: 340)
    let shrunk = place(CGRect(x: 0, y: 0, width: 520, height: 340), on: tiny)
    check(shrunk.width <= 520 && shrunk.height <= 340 && shrunk.width >= least.width - 1 && tiny.contains(shrunk)
          && abs(shrunk.width / shrunk.height - video.width / video.height) < 0.01,
          "video window: on a screen too small for it, smaller and the same shape (\(shrunk))")
    check(place(theirs, size: spot.size) == spot, "video window: placing it twice leaves it where the first put it")
    // (2026-12-04) A window halved for casting is placed the same way at its own size.
    let castingSize = CGSize(width: 400, height: 283)
    let castingLeast = CGSize(width: VideoWindowGeometry.castingPictureMinimum.width,
                              height: VideoWindowGeometry.castingPictureMinimum.height + 58)
    let halved = VideoWindowGeometry.place(size: castingSize, minimum: castingLeast, over: theirs, on: screen)
    check(halved == CGRect(x: 1025, y: 455, width: 400, height: 283),
          "video window: one halved for casting opens in the same place at its own size (\(halved))")
    check(VideoWindowGeometry.castingPictureMinimum.width <= 400 && VideoWindowGeometry.castingPictureMinimum.height <= 225
          && VideoWindowGeometry.pictureMinimum == CGSize(width: 480, height: 270),
          "video window: the window halved for casting (at least 400 by 225) is never under the casting minimum")

    // (2026-12-12) A main window too short for a film's Play button grows once, keeping its top.
    let grown = VideoWindowGeometry.grown(theirs, toHeight: 680, on: screen)
    check(grown == CGRect(x: 1126, y: 355, width: 980, height: 680),
          "main window: 649 high grows to 680, its top edge where it was (\(grown))")
    check(VideoWindowGeometry.grown(CGRect(x: 0, y: 100, width: 980, height: 746), toHeight: 680, on: screen) == CGRect(x: 0, y: 100, width: 980, height: 746),
          "main window: one already tall enough is left as it is")
    let nearFoot = VideoWindowGeometry.grown(CGRect(x: 0, y: 10, width: 980, height: 600), toHeight: 680, on: screen)
    check(nearFoot.minY == 0 && nearFoot.height == 680,
          "main window: at the foot of the screen it grows up instead (\(nearFoot))")
    let small = CGRect(x: 0, y: 0, width: 1280, height: 640)
    let capped = VideoWindowGeometry.grown(CGRect(x: 0, y: 40, width: 980, height: 560), toHeight: 680, on: small)
    check(capped.height == 640 && small.contains(capped),
          "main window: never taller than the screen (\(capped))")

    // (2026-12-04) A place chosen by hand is given up when it is off the screens or mostly so.
    let second = CGRect(x: 2560, y: 0, width: 1920, height: 1080)
    func off(_ frame: CGRect) -> Bool { VideoWindowGeometry.isMostlyOffScreen(frame, screens: [screen, second]) }
    check(!off(CGRect(x: 100, y: 100, width: 960, height: 568)) && !off(CGRect(x: 3000, y: 100, width: 960, height: 568)),
          "video window: a place on either screen is kept")
    check(!off(CGRect(x: 2100, y: 100, width: 960, height: 568)),
          "video window: a place across two screens is kept")
    check(off(CGRect(x: 5000, y: 100, width: 960, height: 568)) && off(CGRect(x: 100, y: 1300, width: 960, height: 568)),
          "video window: a place off every screen (a display unplugged) is given up")
    check(off(CGRect(x: -600, y: 100, width: 960, height: 568)) && !off(CGRect(x: -300, y: 100, width: 960, height: 568)),
          "video window: given up when more than half of it is off the screens, kept when less is")

    let none = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
    let pictureLeast = CGSize(width: 480, height: 270)
    func room(_ shape: CGFloat, _ width: CGFloat, bar: CGFloat = 0, most: CGSize = none) -> CGSize {
        VideoWindowGeometry.room(forShape: shape, width: width, bar: bar, minimum: pictureLeast, most: most)
    }
    check(room(16.0 / 9, 960) == CGSize(width: 960, height: 540) && room(16.0 / 9, 960, bar: 29) == CGSize(width: 960, height: 569),
          "picture fit: a 16:9 video 960 wide gets 540 of height, and the bar's height on top of that")
    check(room(4.0 / 3, 960) == CGSize(width: 960, height: 720) && room(2.39, 960).height == 402,
          "picture fit: the height follows the video's own shape (4:3 \(room(4.0 / 3, 960)), 2.39:1 \(room(2.39, 960)))")
    let scope = room(2.39, 480)
    check(scope == CGSize(width: 645, height: 270),
          "picture fit: a wide film at the smallest width gets a wider window, not bars (\(scope))")
    let portrait = room(9.0 / 16, 960, most: CGSize(width: 2000, height: 1300))
    check(portrait == CGSize(width: 731, height: 1300),
          "picture fit: a tall video stops at the screen and gives up width to keep its shape (\(portrait))")
    let tight = room(16.0 / 9, 1200, bar: 29, most: CGSize(width: 800, height: 2000))
    check(tight == CGSize(width: 800, height: 479), "picture fit: no wider than the screen has room for (\(tight))")
    let cramped = room(16.0 / 9, 480, most: CGSize(width: 300, height: 200))
    check(cramped == CGSize(width: 480, height: 270), "picture fit: never under the smallest picture (\(cramped))")
    check(room(0, 700, bar: 20) == CGSize(width: 700, height: 290) && room(.nan, 700).width == 700,
          "picture fit: a shape that isn't one leaves the width alone")
}
