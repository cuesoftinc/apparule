import 'package:material_ui/material_ui.dart';

// Phosphor glyphs by code point from the phosphor_flutter 2.1.0 fonts
// (MIT). Only the package's font files are used: its Dart classes extend
// the final IconData and do not compile on Flutter 3.44, and they mirror
// every glyph in right-to-left layouts. The comment after each entry is the
// Phosphor glyph name.
const String _package = 'phosphor_flutter';
const String _regular = 'PhosphorRegular';
const String _fill = 'PhosphorFill';

/// The app's one icon vocabulary: Phosphor Regular (1.5 px stroke on the 24
/// grid), named by meaning. `<name>Filled` is the Phosphor Fill twin of a
/// glyph that toggles an active or selected state. iOS back is
/// [chevronLeft]; Android back is [arrowBack]. Only this file names an icon
/// font (build rule I1).
abstract final class AppIcons {
  static const IconData chevronLeft = IconData(
    0xe138,
    fontFamily: _regular,
    fontPackage: _package,
  ); // caretLeft
  static const IconData edit = IconData(
    0xe3b4,
    fontFamily: _regular,
    fontPackage: _package,
  ); // pencilSimple
  static const IconData check = IconData(
    0xe182,
    fontFamily: _regular,
    fontPackage: _package,
  ); // check
  static const IconData alert = IconData(
    0xe4e0,
    fontFamily: _regular,
    fontPackage: _package,
  ); // warning
  static const IconData alertCircle = IconData(
    0xe4e2,
    fontFamily: _regular,
    fontPackage: _package,
  ); // warningCircle
  static const IconData info = IconData(
    0xe2ce,
    fontFamily: _regular,
    fontPackage: _package,
  ); // info
  static const IconData cloudOff = IconData(
    0xe1b6,
    fontFamily: _regular,
    fontPackage: _package,
  ); // cloudSlash
  static const IconData wifiOff = IconData(
    0xe4f2,
    fontFamily: _regular,
    fontPackage: _package,
  ); // wifiSlash
  static const IconData heart = IconData(
    0xe2a8,
    fontFamily: _regular,
    fontPackage: _package,
  ); // heart
  static const IconData heartFilled = IconData(
    0xe2a8,
    fontFamily: _fill,
    fontPackage: _package,
  ); // heart
  static const IconData comment = IconData(
    0xe168,
    fontFamily: _regular,
    fontPackage: _package,
  ); // chatCircle
  static const IconData reply = IconData(
    0xe024,
    fontFamily: _regular,
    fontPackage: _package,
  ); // arrowBendUpLeft
  static const IconData help = IconData(
    0xe3e8,
    fontFamily: _regular,
    fontPackage: _package,
  ); // question
  static const IconData bookmark = IconData(
    0xe0ea,
    fontFamily: _regular,
    fontPackage: _package,
  ); // bookmarkSimple
  static const IconData bookmarkFilled = IconData(
    0xe0ea,
    fontFamily: _fill,
    fontPackage: _package,
  ); // bookmarkSimple
  static const IconData share = IconData(
    0xe408,
    fontFamily: _regular,
    fontPackage: _package,
  ); // shareNetwork
  static const IconData arrowBack = IconData(
    0xe058,
    fontFamily: _regular,
    fontPackage: _package,
  ); // arrowLeft
  static const IconData home = IconData(
    0xe2c2,
    fontFamily: _regular,
    fontPackage: _package,
  ); // house
  static const IconData homeFilled = IconData(
    0xe2c2,
    fontFamily: _fill,
    fontPackage: _package,
  ); // house
  static const IconData search = IconData(
    0xe30c,
    fontFamily: _regular,
    fontPackage: _package,
  ); // magnifyingGlass
  static const IconData searchOff = IconData(
    0xe30e,
    fontFamily: _regular,
    fontPackage: _package,
  ); // magnifyingGlassMinus
  static const IconData shirt = IconData(
    0xe670,
    fontFamily: _regular,
    fontPackage: _package,
  ); // tShirt
  static const IconData bag = IconData(
    0xe29c,
    fontFamily: _regular,
    fontPackage: _package,
  ); // handbag
  static const IconData user = IconData(
    0xe4c2,
    fontFamily: _regular,
    fontPackage: _package,
  ); // user
  static const IconData userFilled = IconData(
    0xe4c2,
    fontFamily: _fill,
    fontPackage: _package,
  ); // user
  static const IconData mail = IconData(
    0xe218,
    fontFamily: _regular,
    fontPackage: _package,
  ); // envelopeSimple
  static const IconData play = IconData(
    0xe3d0,
    fontFamily: _regular,
    fontPackage: _package,
  ); // play
  static const IconData ruler = IconData(
    0xe6b8,
    fontFamily: _regular,
    fontPackage: _package,
  ); // ruler
  static const IconData rulerFilled = IconData(
    0xe6b8,
    fontFamily: _fill,
    fontPackage: _package,
  ); // ruler
  static const IconData pencilRuler = IconData(
    0xe906,
    fontFamily: _regular,
    fontPackage: _package,
  ); // pencilRuler
  static const IconData reels = IconData(
    0xe8c2,
    fontFamily: _regular,
    fontPackage: _package,
  ); // filmSlate
  static const IconData reelsFilled = IconData(
    0xe8c2,
    fontFamily: _fill,
    fontPackage: _package,
  ); // filmSlate
  static const IconData messages = IconData(
    0xe398,
    fontFamily: _regular,
    fontPackage: _package,
  ); // paperPlaneTilt
  static const IconData messagesFilled = IconData(
    0xe398,
    fontFamily: _fill,
    fontPackage: _package,
  ); // paperPlaneTilt
  static const IconData discover = IconData(
    0xe1c8,
    fontFamily: _regular,
    fontPackage: _package,
  ); // compass
  static const IconData discoverFilled = IconData(
    0xe1c8,
    fontFamily: _fill,
    fontPackage: _package,
  ); // compass
  static const IconData bell = IconData(
    0xe0ce,
    fontFamily: _regular,
    fontPackage: _package,
  ); // bell
  static const IconData bellFilled = IconData(
    0xe0ce,
    fontFamily: _fill,
    fontPackage: _package,
  ); // bell
  static const IconData plus = IconData(
    0xe3d4,
    fontFamily: _regular,
    fontPackage: _package,
  ); // plus
  static const IconData minus = IconData(
    0xe32a,
    fontFamily: _regular,
    fontPackage: _package,
  ); // minus
  static const IconData filter = IconData(
    0xe434,
    fontFamily: _regular,
    fontPackage: _package,
  ); // slidersHorizontal
  static const IconData more = IconData(
    0xe1fe,
    fontFamily: _regular,
    fontPackage: _package,
  ); // dotsThree
  static const IconData repost = IconData(
    0xe3f6,
    fontFamily: _regular,
    fontPackage: _package,
  ); // repeat
  static const IconData volumeOn = IconData(
    0xe44a,
    fontFamily: _regular,
    fontPackage: _package,
  ); // speakerHigh
  static const IconData volumeOff = IconData(
    0xe458,
    fontFamily: _regular,
    fontPackage: _package,
  ); // speakerSimpleX
  static const IconData close = IconData(
    0xe4f6,
    fontFamily: _regular,
    fontPackage: _package,
  ); // x
  static const IconData chevronRight = IconData(
    0xe13a,
    fontFamily: _regular,
    fontPackage: _package,
  ); // caretRight
  static const IconData camera = IconData(
    0xe10e,
    fontFamily: _regular,
    fontPackage: _package,
  ); // camera
  static const IconData image = IconData(
    0xe2ca,
    fontFamily: _regular,
    fontPackage: _package,
  ); // image
  static const IconData imageAdd = IconData(
    0xe834,
    fontFamily: _regular,
    fontPackage: _package,
  ); // imagesSquare
  static const IconData video = IconData(
    0xe4da,
    fontFamily: _regular,
    fontPackage: _package,
  ); // videoCamera
  static const IconData videoOff = IconData(
    0xe4dc,
    fontFamily: _regular,
    fontPackage: _package,
  ); // videoCameraSlash
  static const IconData mic = IconData(
    0xe326,
    fontFamily: _regular,
    fontPackage: _package,
  ); // microphone
  static const IconData micOff = IconData(
    0xe328,
    fontFamily: _regular,
    fontPackage: _package,
  ); // microphoneSlash
  static const IconData pause = IconData(
    0xe39e,
    fontFamily: _regular,
    fontPackage: _package,
  ); // pause
  static const IconData users = IconData(
    0xe4d6,
    fontFamily: _regular,
    fontPackage: _package,
  ); // users
  static const IconData userPlus = IconData(
    0xe4d0,
    fontFamily: _regular,
    fontPackage: _package,
  ); // userPlus
  static const IconData block = IconData(
    0xe3de,
    fontFamily: _regular,
    fontPackage: _package,
  ); // prohibit
  static const IconData flag = IconData(
    0xe244,
    fontFamily: _regular,
    fontPackage: _package,
  ); // flag
  static const IconData trash = IconData(
    0xe4a6,
    fontFamily: _regular,
    fontPackage: _package,
  ); // trash
  static const IconData link = IconData(
    0xe2e2,
    fontFamily: _regular,
    fontPackage: _package,
  ); // link
  static const IconData copy = IconData(
    0xe1ca,
    fontFamily: _regular,
    fontPackage: _package,
  ); // copy
  static const IconData download = IconData(
    0xe20c,
    fontFamily: _regular,
    fontPackage: _package,
  ); // downloadSimple
  static const IconData undo = IconData(
    0xe08a,
    fontFamily: _regular,
    fontPackage: _package,
  ); // arrowUUpLeft
  static const IconData eye = IconData(
    0xe220,
    fontFamily: _regular,
    fontPackage: _package,
  ); // eye
  static const IconData clock = IconData(
    0xe19a,
    fontFamily: _regular,
    fontPackage: _package,
  ); // clock
  static const IconData mapPin = IconData(
    0xe316,
    fontFamily: _regular,
    fontPackage: _package,
  ); // mapPin
  static const IconData calendar = IconData(
    0xe108,
    fontFamily: _regular,
    fontPackage: _package,
  ); // calendar
  static const IconData calendarDays = IconData(
    0xe7b4,
    fontFamily: _regular,
    fontPackage: _package,
  ); // calendarDots
  static const IconData calendarPlus = IconData(
    0xe714,
    fontFamily: _regular,
    fontPackage: _package,
  ); // calendarPlus
  static const IconData sparkles = IconData(
    0xe6a2,
    fontFamily: _regular,
    fontPackage: _package,
  ); // sparkle
  static const IconData megaphone = IconData(
    0xe324,
    fontFamily: _regular,
    fontPackage: _package,
  ); // megaphone
  static const IconData circleCheck = IconData(
    0xe184,
    fontFamily: _regular,
    fontPackage: _package,
  ); // checkCircle
  static const IconData shieldCheck = IconData(
    0xe40c,
    fontFamily: _regular,
    fontPackage: _package,
  ); // shieldCheck
  static const IconData shieldAlert = IconData(
    0xe412,
    fontFamily: _regular,
    fontPackage: _package,
  ); // shieldWarning
  static const IconData lock = IconData(
    0xe2fa,
    fontFamily: _regular,
    fontPackage: _package,
  ); // lock
  static const IconData tag = IconData(
    0xe478,
    fontFamily: _regular,
    fontPackage: _package,
  ); // tag
  static const IconData ticket = IconData(
    0xe490,
    fontFamily: _regular,
    fontPackage: _package,
  ); // ticket
  static const IconData grid = IconData(
    0xe464,
    fontFamily: _regular,
    fontPackage: _package,
  ); // squaresFour
  static const IconData radio = IconData(
    0xe0f2,
    fontFamily: _regular,
    fontPackage: _package,
  ); // broadcast
  static const IconData tryOn = IconData(
    0xe670,
    fontFamily: _regular,
    fontPackage: _package,
  ); // tShirt
  static const IconData type = IconData(
    0xe48a,
    fontFamily: _regular,
    fontPackage: _package,
  ); // textT
  static const IconData sticker = IconData(
    0xe436,
    fontFamily: _regular,
    fontPackage: _package,
  ); // smiley
  static const IconData note = IconData(
    0xe348,
    fontFamily: _regular,
    fontPackage: _package,
  ); // note
  static const IconData flip = IconData(
    0xe7a4,
    fontFamily: _regular,
    fontPackage: _package,
  ); // cameraRotate
  static const IconData flash = IconData(
    0xe2de,
    fontFamily: _regular,
    fontPackage: _package,
  ); // lightning
  static const IconData timer = IconData(
    0xe492,
    fontFamily: _regular,
    fontPackage: _package,
  ); // timer
  static const IconData scissors = IconData(
    0xeae0,
    fontFamily: _regular,
    fontPackage: _package,
  ); // scissors
  static const IconData music = IconData(
    0xe33c,
    fontFamily: _regular,
    fontPackage: _package,
  ); // musicNote
  static const IconData chevronDown = IconData(
    0xe136,
    fontFamily: _regular,
    fontPackage: _package,
  ); // caretDown
  static const IconData settings = IconData(
    0xe270,
    fontFamily: _regular,
    fontPackage: _package,
  ); // gear
  static const IconData chevronUp = IconData(
    0xe13c,
    fontFamily: _regular,
    fontPackage: _package,
  ); // caretUp
  static const IconData arrowUp = IconData(
    0xe08e,
    fontFamily: _regular,
    fontPackage: _package,
  ); // arrowUp
  static const IconData receipt = IconData(
    0xe3ec,
    fontFamily: _regular,
    fontPackage: _package,
  ); // receipt
  static const IconData wallet = IconData(
    0xe68a,
    fontFamily: _regular,
    fontPackage: _package,
  ); // wallet
  static const IconData creditCard = IconData(
    0xe1d2,
    fontFamily: _regular,
    fontPackage: _package,
  ); // creditCard
  static const IconData bank = IconData(
    0xe0b4,
    fontFamily: _regular,
    fontPackage: _package,
  ); // bank
  static const IconData chart = IconData(
    0xe150,
    fontFamily: _regular,
    fontPackage: _package,
  ); // chartBar
  static const IconData fileText = IconData(
    0xe23a,
    fontFamily: _regular,
    fontPackage: _package,
  ); // fileText
  static const IconData fileCsv = IconData(
    0xeb1c,
    fontFamily: _regular,
    fontPackage: _package,
  ); // fileCsv
  static const IconData flask = IconData(
    0xe79e,
    fontFamily: _regular,
    fontPackage: _package,
  ); // flask
  static const IconData target = IconData(
    0xe47c,
    fontFamily: _regular,
    fontPackage: _package,
  ); // target
  static const IconData globe = IconData(
    0xe288,
    fontFamily: _regular,
    fontPackage: _package,
  ); // globe
}
