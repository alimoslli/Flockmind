"use strict";
var PerchBirds = (() => {
  var __defProp = Object.defineProperty;
  var __getOwnPropDesc = Object.getOwnPropertyDescriptor;
  var __getOwnPropNames = Object.getOwnPropertyNames;
  var __hasOwnProp = Object.prototype.hasOwnProperty;
  var __export = (target, all) => {
    for (var name in all)
      __defProp(target, name, { get: all[name], enumerable: true });
  };
  var __copyProps = (to, from, except, desc) => {
    if (from && typeof from === "object" || typeof from === "function") {
      for (let key of __getOwnPropNames(from))
        if (!__hasOwnProp.call(to, key) && key !== except)
          __defProp(to, key, { get: () => from[key], enumerable: !(desc = __getOwnPropDesc(from, key)) || desc.enumerable });
    }
    return to;
  };
  var __toCommonJS = (mod) => __copyProps(__defProp({}, "__esModule", { value: true }), mod);
  var birds_exports = {};
  __export(birds_exports, {
    KINDS: () => KINDS,
    SPECIES: () => SPECIES,
    SVG_H: () => SVG_H,
    SVG_W: () => SVG_W,
    birdSvg: () => birdSvg
  });
  const K = "#2a2433";
  const SPECIES = {
    chicken: {
      name: "Chicken",
      call: "BAWK!",
      eyes: [[5, 5], [9, 5]],
      beak: { x: 7, y: 7, w: 2, h: 2 },
      lid: "w",
      wing: "s",
      wingY: 11,
      legY: 18,
      pal: { k: K, w: "#fbf6ea", s: "#ddd3bf", r: "#e0473a", o: "#f29a2e" },
      grid: ["................", "....rr.rr.rr....", ".....rrrrrr.....", "....kkkkkkkk....", "...kwwwwwwwwk...", "...kwwwwwwwwk...", "...kwwwwwwwwk...", "...kwwwoowwwk...", "...kwwwoowwwk...", "..kkwwwrrwwwkk..", ".kwwwwwwwwwwwwk.", "kswwwwwwwwwwwwsk", "kswwwwwwwwwwwwsk", "kswwwwwwwwwwwwsk", "kswwwwwwwwwwwwsk", ".kswwwwwwwwwwsk.", "..kkwwwwwwwwkk..", "....kkkkkkkk....", "....oo....oo....", "...ooo....ooo..."]
    },
    duck: {
      name: "Duck",
      call: "QUACK!",
      eyes: [[5, 6], [9, 6]],
      beak: { x: 5, y: 8, w: 6, h: 2 },
      lid: "w",
      wing: "s",
      wingY: 12,
      legY: 18,
      pal: { k: K, w: "#fdfbf5", s: "#dcd6c8", o: "#f7a43a", d: "#dd8419" },
      grid: ["................", ".......kk.......", "......kwwk......", ".....kkwwkk.....", "....kwwwwwwk....", "...kwwwwwwwwk...", "...kwwwwwwwwk...", "...kwwwwwwwwk...", "...kwoooooowk...", "...kkddddddkk...", "..kkwwwwwwwwkk..", ".kswwwwwwwwwwsk.", "kswwwwwwwwwwwwsk", "kswwwwwwwwwwwwsk", "kswwwwwwwwwwwwsk", ".kswwwwwwwwwwsk.", "..kkwwwwwwwwkk..", "....kkkkkkkk....", "...ooo....ooo...", "..oooo....oooo.."]
    },
    owl: {
      name: "Owl",
      call: "HOO!",
      eyes: [[4, 6], [10, 6]],
      eyeArea: [-1, 0, 4, 3],
      beak: { x: 7, y: 7, w: 2, h: 2 },
      lid: "c",
      wing: "d",
      wingY: 12,
      legY: 18,
      pal: { k: K, b: "#8f6d4b", d: "#6b4f35", c: "#ecdcbc", y: "#f7c843", o: "#e2a23a" },
      grid: ["................", "................", ".kk..........kk.", ".kdk........kdk.", "kkddkkkkkkkkddkk", "kbcccccbbcccccbk", "kbcyyyybbyyyycbk", "kbcyyyyooyyyycbk", "kbcyyyyooyyyycbk", "kbcccccbbcccccbk", "kbbbccccccccbbbk", "kdbccdccccdccbdk", "kdbccccccccccbdk", "kdbcdccccccdcbdk", "kdbccccddccccbdk", ".kbbccccccccbbk.", "..kkbbbbbbbbkk..", "....kkkkkkkk....", "....oo....oo....", "...ooo....ooo..."]
    },
    pigeon: {
      name: "Pigeon",
      call: "COO!",
      eyes: [[5, 6], [9, 6]],
      eyeCol: "#f08a3c",
      pupil: true,
      beak: { x: 7, y: 8, w: 2, h: 2 },
      lid: "g",
      wing: "d",
      wingY: 13,
      legY: 18,
      pal: { k: K, g: "#9aa4b2", l: "#c9d0da", n: "#55b094", p: "#8d6bb5", d: "#6f7884", e: "#3b3f45", c: "#f6f3ec", f: "#e98a9c" },
      grid: ["................", "................", "................", ".....kkkkkk.....", "....kggggggk....", "...kggggggggk...", "...kggggggggk...", "...kggggggggk...", "...kgggccgggk...", "...kgggeegggk...", "...knnpnnpnnk...", "..kkpnnpnnpnkk..", ".kdlllllllllldk.", "kddllllllllllddk", "kddllllllllllddk", "kddllllllllllddk", ".kdlllllllllldk.", "..kkkkkkkkkkkk..", "....ff....ff....", "...fff....fff..."]
    },
    flamingo: {
      name: "Flamingo",
      call: "HONK!",
      eyes: [[5, 3], [9, 3]],
      beak: { x: 7, y: 5, w: 2, h: 3 },
      lid: "p",
      wing: "d",
      wingY: 13,
      legY: 17,
      pal: { k: K, p: "#f6a3c0", d: "#e57fa3", w: "#fde9ef", b: "#2b2622", q: "#e0759a" },
      grid: ["................", "......kkkk......", ".....kppppk.....", "....kppppppk....", "....kppppppk....", "....kppwwppk....", ".....kpwwpk.....", "......kbbk......", "......kppk......", "......kppk......", "....kkkppkkk....", "..kkppppppppkk..", ".kppppppppppppk.", "kdppppppppppppdk", "kdppppppppppppdk", ".kdppppppppppdk.", "..kkkkkkkkkkkk..", ".....q....q.....", ".....q....q.....", "....qq....qq...."]
    },
    penguin: {
      name: "Penguin",
      call: "SQUAWK!",
      eyes: [[5, 7], [9, 7]],
      beak: { x: 7, y: 9, w: 2, h: 2 },
      lid: "w",
      wing: "n",
      wingY: 12,
      legY: 18,
      pal: { n: "#2c3346", w: "#fbfaf6", o: "#f29a2e" },
      grid: ["................", "................", "................", "................", ".....nnnnnn.....", "....nnnnnnnn....", "...nnwwwwwwnn...", "...nwwwwwwwwn...", "...nwwwwwwwwn...", "...nwwwoowwwn...", "..nnwwwoowwwnn..", ".nnwwwwwwwwwwnn.", "nnnwwwwwwwwwwnnn", "nnnwwwwwwwwwwnnn", "nnnwwwwwwwwwwnnn", "nnnwwwwwwwwwwnnn", ".nnwwwwwwwwwwnn.", "..nnnwwwwwwnnn..", "....oo....oo....", "...ooo....ooo..."]
    },
    parrot: {
      name: "Parrot",
      call: "HELLO!",
      eyes: [[5, 6], [9, 6]],
      beak: { x: 7, y: 8, w: 2, h: 2 },
      lid: "y",
      wing: "b",
      wingY: 12,
      legY: 18,
      pal: { k: K, g: "#4fb85f", y: "#f9de5b", r: "#e0473a", b: "#3d7fd9", e: "#4a4f58" },
      grid: ["................", "................", "................", ".....kkkkkk.....", "....krrrrrrk....", "...kyyyggyyyk...", "...kyyyggyyyk...", "...kyyyggyyyk...", "...kgggeegggk...", "...kgggeegggk...", "..kkggggggggkk..", ".kggggggggggggk.", "kbbggggggggggbbk", "kbbggggggggggbbk", "kbbggggggggggbbk", ".kbggggggggggbk.", "..kkggggggggkk..", "....kkkkkkkk....", "....ee....ee....", "...eee....eee..."]
    },
    robin: {
      name: "Robin",
      call: "TWEET!",
      eyes: [[5, 7], [9, 7]],
      beak: { x: 7, y: 9, w: 2, h: 2 },
      lid: "o",
      wing: "b",
      wingY: 12,
      legY: 18,
      pal: { k: K, b: "#7d6247", o: "#ef7a3c", w: "#f6efe2", e: "#3b3f45" },
      grid: ["................", "................", "................", "................", ".....kkkkkk.....", "....kbbbbbbk....", "...kbbbbbbbbk...", "...kboooooobk...", "...kboooooobk...", "...kbooeeoobk...", "..kkbooeeoobkk..", ".kbboooooooobbk.", "kbbboooooooobbbk", "kbbbwoooooowbbbk", "kbbbwwwwwwwwbbbk", ".kbbwwwwwwwwbbk.", "..kkwwwwwwwwkk..", "....kkkkkkkk....", "....ee....ee....", "...eee....eee..."]
    },
    canary: {
      name: "Canary",
      call: "CHEEP!",
      eyes: [[5, 7], [9, 7]],
      beak: { x: 7, y: 9, w: 2, h: 2 },
      lid: "y",
      wing: "d",
      wingY: 12,
      legY: 18,
      pal: { k: K, y: "#ffd93b", d: "#e9b21e", l: "#fff0a8", o: "#f28a2e", e: "#c97b4a" },
      grid: ["................", "................", "................", ".......yy.......", ".....kkyykk.....", "....kyyyyyyk....", "...kyyyyyyyyk...", "...kyyyyyyyyk...", "...kyyyyyyyyk...", "...kyyyooyyyk...", "..kkyyyooyyykk..", ".kdyyyyyyyyyydk.", "kddyyyyyyyyyyddk", "kddyylllllllyddk", "kddyylllllllyddk", ".kdyylllllllydk.", "..kkyyyyyyyykk..", "....kkkkkkkk....", "....ee....ee....", "...eee....eee..."]
    },
    crow: {
      name: "Crow",
      call: "CAW!",
      eyes: [[5, 6], [9, 6]],
      eyeCol: "#f2f2f2",
      pupil: true,
      beak: { x: 7, y: 8, w: 2, h: 3 },
      lid: "n",
      wing: "d",
      wingY: 12,
      legY: 18,
      pal: { k: K, n: "#3b4160", d: "#2a2f47", p: "#5b5f8a", g: "#8a8f9c", e: "#55596a" },
      grid: ["................", "................", "................", ".....kkkkkk.....", "....knnnnnnk....", "...knnnnnnnnk...", "...knnnnnnnnk...", "...knnnnnnnnk...", "...knnnggnnnk...", "...knnnggnnnk...", "..kknnnggnnnkk..", ".kdnnnnnnnnnndk.", "kddnnpnnnnpnnddk", "kddnnnnnnnnnnddk", "kddnnnpnnpnnnddk", ".kdnnnnnnnnnndk.", "..kknnnnnnnnkk..", "....kkkkkkkk....", "....ee....ee....", "...eee....eee..."]
    },
    bluejay: {
      name: "Blue jay",
      call: "JAY!",
      eyes: [[5, 6], [9, 6]],
      beak: { x: 7, y: 8, w: 2, h: 2 },
      lid: "w",
      wing: "d",
      wingY: 12,
      legY: 18,
      pal: { k: K, b: "#4a86d8", d: "#2f5fae", w: "#f4f6fa", n: "#1f2638", g: "#5a6070", e: "#55596a" },
      grid: ["................", ".......kk.......", "......kbbk......", ".....kkbbkk.....", "....kbbbbbbk....", "...kbbbbbbbbk...", "...kbwwbbwwbk...", "...kwwwwwwwwk...", "...kwwwggwwwk...", "...knwwggwwnk...", "..kknnnnnnnnkk..", ".kdbwwwwwwwwbdk.", "kddbwwwwwwwwbddk", "kdwbwwwwwwwwbwdk", "kddbwwwwwwwwbddk", ".kdbwwwwwwwwbdk.", "..kkwwwwwwwwkk..", "....kkkkkkkk....", "....ee....ee....", "...eee....eee..."]
    },
    cardinal: {
      name: "Cardinal",
      call: "CHIP!",
      eyes: [[5, 6], [9, 6]],
      beak: { x: 7, y: 8, w: 2, h: 2 },
      lid: "r",
      wing: "d",
      wingY: 12,
      legY: 18,
      pal: { k: K, r: "#d8322f", d: "#a82421", m: "#2a1a1e", o: "#f08a2a", e: "#8a5a4a" },
      grid: ["................", ".......kk.......", "......krrk......", ".....kkrrkk.....", "....krrrrrrk....", "...krrrrrrrrk...", "...krrrrrrrrk...", "...krrmmmmrrk...", "...krmmoommrk...", "...krrmoomrrk...", "..kkrrrrrrrrkk..", ".kdrrrrrrrrrrdk.", "kddrrrrrrrrrrddk", "kddrrrrrrrrrrddk", "kddrrrrrrrrrrddk", ".kdrrrrrrrrrrdk.", "..kkrrrrrrrrkk..", "....kkkkkkkk....", "....ee....ee....", "...eee....eee..."]
    },
    toucan: {
      name: "Toucan",
      call: "CROAK!",
      eyes: [[5, 6], [9, 6]],
      beak: { x: 5, y: 8, w: 6, h: 3 },
      lid: "w",
      wing: "n",
      wingY: 12,
      legY: 18,
      pal: { n: "#23252e", w: "#fbf7ea", o: "#f59a23", y: "#ffd23f", r: "#e0473a", b: "#4aa3df" },
      grid: ["................", "................", "................", ".....nnnnnn.....", "....nnnnnnnn....", "...nnnnnnnnnn...", "...nwwwwwwwwn...", "...nwwwwwwwwn...", "...nwyyyyyywn...", "...nwoooooown...", "..nnwwoooorwnn..", ".nnnwwwoowwwnnn.", "nnnnnwwwwwwnnnnn", "nnnnnnnnnnnnnnnn", "nnnnnnnnnnnnnnnn", ".nnnnnnnnnnnnnn.", "..nnnnnnnnnnnn..", "....nnnnnnnn....", "....bb....bb....", "...bbb....bbb..."]
    },
    peacock: {
      name: "Peacock",
      call: "AAH-OW!",
      eyes: [[5, 5], [9, 5]],
      beak: { x: 7, y: 7, w: 2, h: 2 },
      lid: "t",
      wing: "g",
      wingY: 11,
      legY: 18,
      pal: { k: K, t: "#1e9aae", d: "#147486", g: "#3fbf6f", y: "#f6d743", b: "#2f55c9", o: "#e9b23a", e: "#6b7280" },
      grid: [".....y.yy.y.....", ".....t.tt.t.....", ".....kkkkkk.....", "....kttttttk....", "...kttttttttk...", "...kttttttttk...", "...kttttttttk...", "...ktttootttk...", "...ktttootttk...", "..kkttttttttkk..", ".kgttttttttttgk.", "kggttttttttttggk", "kgbttttttttttbgk", "kggttttttttttggk", "kgyttttttttttygk", ".kgttttttttttgk.", "..kkttttttttkk..", "....kkkkkkkk....", "....ee....ee....", "...eee....eee..."]
    },
    kiwi: {
      name: "Kiwi",
      call: "KEE-WEE!",
      eyes: [[5, 7], [9, 7]],
      beak: { x: 7, y: 9, w: 2, h: 6 },
      lid: "b",
      wing: "d",
      wingY: 12,
      legY: 18,
      pal: { k: K, b: "#8a6a4a", d: "#6e5238", l: "#a8875f", o: "#e8d2a6", e: "#9a7b5a" },
      grid: ["................", "................", "................", "................", ".....kkkkkk.....", "...kkbbbbbbkk...", "..kbbbbbbbbbbk..", ".kbbbbbbbbbbbbk.", ".kbblbbbbbblbbk.", "kbbbbbboobbbbbbk", "kbblbbboobbblbbk", "kbbbbbboobbbbbbk", "kdbbbbboobbbbbdk", "kdblbbboobbblbdk", ".kbbbbboobbbbbk.", ".kbbbbbbbbbbbbk.", "..kkbbbbbbbbkk..", "....kkkkkkkk....", "....ee....ee....", "...eee....eee..."]
    },
    turkey: {
      name: "Turkey",
      call: "GOBBLE!",
      eyes: [[5, 6], [9, 6]],
      beak: { x: 7, y: 8, w: 2, h: 2 },
      lid: "h",
      wing: "d",
      wingY: 12,
      legY: 18,
      pal: { k: K, b: "#7a5236", d: "#5c3c26", f: "#c9773a", y: "#f1c14e", r: "#d8362f", o: "#f2b233", h: "#c9a79c", e: "#b98a4e" },
      grid: ["..yy.yy..yy.yy..", ".yffyffyyffyffy.", "yffffffffffffffy", "yffffkkkkkkffffy", "yfffkhhhhhhkfffy", "yffkhhhhhhhhkffy", "yffkhhhhhhhhkffy", "yffkhhhhhhhhkffy", ".yfkhhhoohhhkfy.", ".yfkhhhoorhhkfy.", "..kkbbbbbrbbkk..", ".kdbbbbbbbbbbdk.", "kddbbbbbbbbbbddk", "kddbbbbbbbbbbddk", "kddbbbbbbbbbbddk", ".kdbbbbbbbbbbdk.", "..kkbbbbbbbbkk..", "....kkkkkkkk....", "....ee....ee....", "...eee....eee..."]
    },
    hen: {
      name: "Hen",
      call: "CLUCK!",
      eyes: [[5, 5], [9, 5]],
      beak: { x: 7, y: 7, w: 2, h: 2 },
      lid: "b",
      wing: "s",
      wingY: 11,
      legY: 18,
      pal: { k: K, b: "#c58a52", s: "#a36d3c", l: "#e0b07a", r: "#e0473a", o: "#f29a2e" },
      grid: ["................", ".....rr..rr.....", "......rrrr......", "....kkkkkkkk....", "...kbbbbbbbbk...", "...kbbbbbbbbk...", "...kbbbbbbbbk...", "...kbbboobbbk...", "...kbbboobbbk...", "..kkbbbrrbbbkk..", ".kbblbbbbbblbbk.", "ksbbbblbblbbbbsk", "ksblbbbbbbbblbsk", "ksbbbblbblbbbbsk", "ksbbbbbbbbbbbbsk", ".ksbbbbbbbbbbsk.", "..kkbbbbbbbbkk..", "....kkkkkkkk....", "....oo....oo....", "...ooo....ooo..."]
    },
    rooster: {
      name: "Rooster",
      call: "COCK-A-DOODLE-DOO!",
      eyes: [[5, 5], [9, 5]],
      beak: { x: 7, y: 7, w: 2, h: 2 },
      lid: "g",
      wing: "d",
      wingY: 11,
      legY: 18,
      pal: { k: K, r: "#e0473a", g: "#e8b04a", b: "#b5522c", d: "#8a3a20", t: "#1f6b5a", o: "#f29a2e" },
      grid: ["....rr.rr.rr....", "....rrrrrrrr....", ".....rrrrrr.....", "....kkkkkkkk....", "...kggggggggk...", "...kggggggggk...", "...kggggggggk...", "...kgggoogggk...", "...kggroorggk...", ".tkkggrrrrggkkt.", "ttkbbbbbbbbbbktt", "tkdbbbbbbbbbbdkt", "tkdbbbbbbbbbbdkt", ".kdbbbbbbbbbbdk.", ".kdbbbbbbbbbbdk.", "..kdbbbbbbbbdk..", "...kkbbbbbbkk...", "....kkkkkkkk....", "....oo....oo....", "...ooo....ooo..."]
    },
    goose: {
      name: "Goose",
      call: "HONK HONK!",
      eyes: [[5, 3], [9, 3]],
      beak: { x: 7, y: 5, w: 2, h: 2 },
      lid: "w",
      wing: "s",
      wingY: 13,
      legY: 17,
      pal: { k: K, w: "#f7f5ee", s: "#cfc9bb", o: "#f08a2a", e: "#f08a2a" },
      grid: ["................", "......kkkk......", ".....kwwwwk.....", "....kwwwwwwk....", "....kwwwwwwk....", "....kwwoowwk....", ".....kwoowk.....", "......kwwk......", "......kwwk......", "......kwwk......", "....kkkwwkkk....", "..kkwwwwwwwwkk..", ".kwwwwwwwwwwwwk.", "kswwwwwwwwwwwwsk", "kswwwwwwwwwwwwsk", ".kswwwwwwwwwwsk.", "..kkkkkkkkkkkk..", ".....e....e.....", ".....e....e.....", "....ee....ee...."]
    }
  };
  const FARM = ["chicken", "duck", "hen", "rooster", "goose", "turkey"];
  // Vesper: the one-of-a-kind bird. It hatches from your 100th finished task and is never given out by itself.
  // Drawn by hand at twice the flock's detail (the `fine` grid, 32 x 40 half-cells): a crown of three gold-tipped plumes,
  // gold lines by the eyes, a feathered chest and folded wings. Its eyes, mouth and twinkling crest tips are in
  // half-cells too. The key stays "phoenix" so a bird already earned stays earned.
  SPECIES.phoenix = {
    name: "Vesper",
    call: "VEEEP!",
    rare: true,
    noWings: true,
    eyes: [[6, 7], [9, 7]],
    beak: {"x": 7, "y": 8, "w": 2, "h": 2},
    lid: "V",
    wing: "D",
    wingY: 11,
    legY: 18,
    eyeCol: "#2a2433",
    fineEyes: [[12, 14, 2, 3], [18, 14, 2, 3]],
    fineMouth: [15, 18, 2, 1],
    twinkle: [[15, 2], [8, 4], [23, 4]],
    pal: {"B": "#b8741c", "D": "#4d3a9a", "E": "#3a2b80", "F": "#f1e9fb", "J": "#fff0b8", "V": "#6f55c9", "b": "#f2b23b", "f": "#cbb9ee", "j": "#ffc24a", "k": "#2a2433", "l": "#9a8cc4", "o": "#d08a1e", "v": "#8f78e2", "w": "#ffffff"},
    grid: [
      ".......kk.......",
      "....j.kjjk.j....",
      "...kjk.vV.kjk...",
      "....kVkvVkVk....",
      "......kvVk......",
      "......VVVV......",
      ".....VVVVVV.....",
      "....kjkVVkjk....",
      "....kVVVVVVk....",
      ".....VVVVVV.....",
      ".....VVVVVV.....",
      "....kVVFFVVk....",
      "....DDffffDD....",
      "...kDvFFFFvDk...",
      "...kDvFFFFvDk...",
      "....DDFffFDD....",
      "....kEDVVDEk....",
      ".....DDDDDD.....",
      "......l..l......",
      "......l..l......",
    ],
    fine: [
      "................................",
      "..............kjjk..............",
      "........kk...kjJjjk...kk........",
      ".......kjjk..kjJjjk..kjjk.......",
      "......kjJjk...kjjk...kjJjk......",
      ".......kjjkk..kvVk..kkjjk.......",
      "........kkVVk.kvVk.kVVkk........",
      "..........kkVkkvVkkVkk..........",
      "............kVkvVkVk............",
      ".............kVvVVk.............",
      "............kVVVVVVk............",
      "...........kVvvVVVVVk...........",
      "..........kVvVVVVVVVVk..........",
      ".........kVvVVVVVVVVVVk.........",
      ".........kjVwkVVVVwkVjk.........",
      ".........kjjkkVVVVkkjjk.........",
      ".........kVVkkVVVVkkVVk.........",
      ".........kVVVVbbbBVVVVk.........",
      ".........kVVVVVbBVVVVVk.........",
      "..........kVVVVooVVVVk..........",
      "..........kVVVVVVVVVVk..........",
      "..........kVVVVVVVVVVk..........",
      ".........kVVVVFFFFVVVVk.........",
      "........kDDDvFFFFFFvDDDk........",
      "........kDDDfFFffFFfDDDk........",
      ".......kDDDvFffFFffFvDDDk.......",
      ".......kDEDvFFFFFFFFvDEDk.......",
      ".......kDDEvfFfFFfFfvEDDk.......",
      ".......kDDDvFFFffFFFvDDDk.......",
      ".......kDEDvFFFFFFFFvDEDk.......",
      ".......kDDEvVFfFFfFVvEDDk.......",
      "........kDDDDFFffFFDDDDk........",
      "........kDEDDVFFFFVDDEDk........",
      ".........kDEDDVVVVDDEDk.........",
      "..........kDDDDVVDDDDk..........",
      "..........kDDkkDDkkDDk..........",
      "...........kkl.kk.lkk...........",
      ".............l....l.............",
      ".............l....l.............",
      "............lll..lll............",
    ]
  };
  const KINDS = [...FARM, ...Object.keys(SPECIES).filter((k) => !FARM.includes(k))];
  const SVG_W = 68;
  const SVG_H = 30;
  const OX = 5;
  const OY = 8;
  const EYE = "#1d1b22";
  const GREY = "#7d8797";
  const r = (x, y, w, h, c) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="${c}"/>`;
  const fade = (values, dur) => `<animate attributeName="opacity" values="${values}" dur="${dur}" repeatCount="indefinite" calcMode="discrete"/>`;
  const move = (values, dur) => `<animateTransform attributeName="transform" type="translate" values="${values}" dur="${dur}" repeatCount="indefinite" calcMode="discrete"/>`;
  const glyph = (rows, x, y, c) => rows.map((row, j) => [...row].map((ch, i) => ch === "#" ? r(x + i, y + j, 1, 1, c) : "").join("")).join("");
  // The Mac app's clock moves a bird one step about six times a second; these play the same steps.
  const TICK = 1 / 6;
  const steps = (xs, ys) => {
    const n = Math.max(xs.length, ys.length);
    return move(Array.from({ length: n }, (_, i) => `${xs[i % xs.length] ?? 0} ${ys[i % ys.length] ?? 0}`).join(";"), `${(n * TICK).toFixed(3)}s`);
  };
  const shown = (on) => fade(on.map((v) => (v ? 1 : 0)).join(";"), `${(on.length * TICK).toFixed(3)}s`);
  // How a bird moves in each mood, one step a tick, in cells: the whole bird (x, y; up is negative) and how far its
  // body sinks over its feet (bob). Kept the same as birdMotion in Birds.swift.
  const MOTION = {
    onit: { y: [0, -2, -2, 0], bob: [1, 0, 0, 0] },
    needs: { y: [0, -1, -2, -2, -1, 0], bob: [1, 0, 0, 0, 0, 0] },
    done: { y: [0, -2, -2, 0, 0, 0], bob: [1, 0, 0, 1, 0, 0] },
    failed: { x: [0, -1, 0, 1] },
    hum: { x: [0, 1, 2, 1, 0, -1, -2, -1] },
    stretch: { y: [0, 0, 0, -1, -1, -1, -1, -1, -1, 0, 0, 0] },
    working: { bob: [0, 1, 0, 1, 0, 0, 0, 0] },
    thinking: { bob: [0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1] },
    asleep: { bob: [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1] },
    egg: { bob: [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0] },
    peck: { bob: [0, 2, 2, 0, 2, 2, 0, 0, 0, 0] },
    waiting: { x: [0, -1, 0, -1, 0, 0, 0, 0] },
    catch: { bob: [0, 0, 0, 0, 0, 0, 0, 1, 0] },
  };
  // A sign over a bird (a thought, a Z, a note): "#" in its colour, with ink around it so it shows on any desktop,
  // light or dark. A solid sign gets a rounded outline; an open one (a Z, a note, a spark) sits on a little ink tile,
  // so its shape still reads on a light desktop.
  const sign = (rows, x, y, fill) => {
    const at = (i, j) => (rows[j] ?? "")[i] ?? ".";
    const width = Math.max(...rows.map((row) => row.length));
    const open = OPEN.has(rows);
    let out = "";
    for (let j = -1; j <= rows.length; j++) {
      for (let i = -1; i <= width; i++) {
        if (at(i, j) === "#") out += r(x + i, y + j, 1, 1, fill);
        else if (at(i - 1, j) === "#" || at(i + 1, j) === "#" || at(i, j - 1) === "#" || at(i, j + 1) === "#") out += r(x + i, y + j, 1, 1, K);
        else if (open && (at(i - 1, j - 1) === "#" || at(i + 1, j - 1) === "#" || at(i - 1, j + 1) === "#" || at(i + 1, j + 1) === "#")) out += r(x + i, y + j, 1, 1, K);
      }
    }
    return out;
  };
  const SIGNS = {
    cloud: [".#######.", "#########", "#########", ".#######."],
    z: ["#####", "...#.", "..#..", ".#...", "#####"],
    note: ["..#", "..#", "###", "###"],
    bang: ["##", "##", "##", "##", "##", "..", "##", "##"],
    spark: [".#.", "###", ".#."],
  };
  const OPEN = new Set([SIGNS.z, SIGNS.note, SIGNS.spark]);
  // The top row of a bird's drawing, so signs float just over its head.
  const topRow = (S) => {
    if (S.fine) return Math.floor(S.fine.findIndex((row) => /[^.]/.test(row)) / 2);
    return Math.max(0, S.grid.findIndex((row) => /[^.]/.test(row)));
  };
  // Each sprite is drawn at twice its grid: Scale2x rounds the stair-step edges, then a light rim on top edges and a
  // soft shade on bottom edges give the feathers more detail. Faces and moods still use the 16 x 20 grid.
  const tone = (hex, amt) => {
    const n = parseInt(hex.slice(1), 16);
    const ch = [n >> 16, (n >> 8) & 255, n & 255].map(v => Math.round(amt >= 0 ? v + (255 - v) * amt : v * (1 + amt)));
    return "#" + ch.map(v => v.toString(16).padStart(2, "0")).join("");
  };
  const fine = new Map();
  function fineGrid(S) {
    if (fine.has(S)) return fine.get(S);
    // A bird drawn by hand at the finer size is used as it is: its light and shade are already drawn in.
    if (S.fine) {
      const own = S.fine.map((row) => [...row].map((ch) => ch === "." ? null : S.pal[ch] ?? EYE));
      fine.set(S, own);
      return own;
    }
    const at = (x, y) => (S.grid[y] ?? "")[x] ?? ".";
    const out = [];
    for (let y = 0; y < 20; y++) {
      const top = [], bottom = [];
      for (let x = 0; x < 16; x++) {
        const P = at(x, y), A = at(x, y - 1), B = at(x + 1, y), C = at(x - 1, y), D = at(x, y + 1);
        top.push(C === A && C !== D && A !== B ? A : P, A === B && A !== C && B !== D ? B : P);
        bottom.push(D === C && D !== B && C !== A ? C : P, B === D && B !== A && D !== C ? D : P);
      }
      out.push(top, bottom);
    }
    // Colors: outline stays; a fill pixel just under the outline is lit, one just above it is shaded.
    const colors = out.map((row, y) => row.map((ch, x) => {
      if (ch === ".") return null;
      const base = S.pal[ch] ?? EYE;
      if (ch === "k") return base;
      const up = (out[y - 1] ?? [])[x], down = (out[y + 1] ?? [])[x];
      if (up === "k" || up === "." || up === undefined) return tone(base, 0.28);
      if (down === "k" || down === "." || down === undefined) return tone(base, -0.14);
      return base;
    }));
    fine.set(S, colors);
    return colors;
  }
  function cells(S, from, to, keep) {
    const g = fineGrid(S);
    let out = "";
    for (let y = from * 2; y < to * 2; y++) {
      const row = g[y];
      let x = 0;
      while (x < 32) {
        const c = row[x];
        if (!c || !keep(x >> 1, y >> 1)) { x++; continue; }
        let w = 1;
        while (x + w < 32 && row[x + w] === c && keep((x + w) >> 1, y >> 1)) w++;
        out += r(x / 2, y / 2, w / 2, 0.5, c);
        x += w;
      }
    }
    return out;
  }
  function eyes(S, look, hi) {
    // Eyes given in half-cells (a bird drawn at the finer size): the same looks, at that size.
    if (S.fineEyes) return S.fineEyes.map(([x = 0, y = 0, w = 2, h = 2]) => {
      const X = x / 2, Y = y / 2, W = w / 2, H = h / 2;
      if (look === "open") return r(X, Y, W, H, S.eyeCol ?? EYE) + r(X + (hi === 1 ? W - 0.5 : 0), Y + (hi === 2 ? 0.5 : 0), 0.5, 0.5, "#ffffff");
      return r(X, Y, W, H, S.pal[S.lid] ?? "#ffffff") + r(X, look === "happy" ? Y : Y + H - 0.5, W, 0.5, EYE);
    }).join("");
    return S.eyes.map(([ex = 0, ey = 0], i) => {
      const [ax = 0, ay = 0, aw = 2, ah = 2] = S.eyeArea ?? [0, 0, 2, 2];
      if (look === "open") {
        const dot = S.pupil ? r(ex + (i === 0 ? 1 : 0), ey + 1, 1, 1, EYE) : r(ex + (hi === 1 ? 1 : 0), ey + (hi === 2 ? 1 : 0), 1, 1, "#ffffff");
        return r(ex, ey, 2, 2, S.eyeCol ?? EYE) + dot;
      }
      return r(ex + ax, ey + ay, aw, ah, S.pal[S.lid] ?? "#ffffff") + r(ex + ax, look === "happy" ? ey : ey + 1, aw, 1, EYE);
    }).join("");
  }
  const EGG = [".kkk.", "kwwwk", "kwwwk", "kwwsk", "kwssk", ".kkk."];
  const EGG_PAL = { k: K, w: "#fbf1dc", s: "#e2d3b1" };
  const sprite = (rows, pal, x, y) => rows.map((row, j) => [...row].map((ch, i) => ch === "." ? "" : r(x + i, y + j, 1, 1, pal[ch] ?? EYE)).join("")).join("");
  // Eggs at twice the grid too: a lit cap, a shaded side.
  const EGG2 = ["...kkkk...", "..kwhwwk..", ".kwhhwwwk.", ".kwhwwwwk.", "kwwwwwwwwk", "kwwwwwwwsk", "kwwwwwwwsk", "kwwwwwwssk", "kwwwwwsssk", ".kwwwssssk", "..kkkkkkk."];
  const EGG2_PAL = { k: K, w: "#fbf1dc", h: "#ffffff", s: "#e2d3b1" };
  const fineEgg = (x, y) => EGG2.map((row, j) => [...row].map((ch, i) => ch === "." ? "" : r(x + i / 2, y + j / 2, 0.5, 0.5, EGG2_PAL[ch])).join("")).join("");
  function birdSvg(kind, mood, eggs, helpers = 0, bare = false, signs = true) {
    const S = SPECIES[kind] ?? SPECIES.chicken;
    const happy = mood === "egg" || mood === "done" || mood === "onit" || mood === "hum" || mood === "stretch";
    const sleepy = mood === "asleep" || mood === "wait";
    const hi = mood === "working" || mood === "peck" ? 2 : mood === "thinking" ? 1 : 0;
    const tuck = mood === "wait";
    const tap = mood === "waiting" || mood === "pace";
    let legs = cells(S, S.legY, 20, (x) => !(tuck || tap) || x < 8);
    if (tuck) legs += r(9, S.legY - 1, 2, 1, S.pal[(S.grid[19] ?? "").replace(/\./g, "")[0] ?? "k"] ?? EYE);
    if (tap && mood === "pace") legs += `<g>${cells(S, S.legY, 20, (x) => x >= 8)}${move("0 0;0 -1;0 0;0 0", "0.4s")}</g>`;
    else if (tap) legs += `<g>${cells(S, S.legY, 20, (x) => x >= 8)}${steps([0], [0, -1, 0, -1, 0, 0, 0, 0])}</g>`;
    let body = cells(S, 0, S.legY, () => true);
    if (happy) body += eyes(S, "happy", hi);
    else if (sleepy) body += eyes(S, "closed", hi) + (mood === "wait" ? `<g opacity="0">${eyes(S, "open", 0)}${fade("0;0;0;0;0;0;1;0", "4s")}</g>` : "");
    else body += eyes(S, "open", hi) + `<g opacity="0">${eyes(S, "closed", hi)}${fade("0;0;0;0;0;0;0;0;0;0;0;1", "3.6s")}</g>`;
    if ((mood === "egg" || mood === "done" || mood === "failed") && !S.fineEyes) body += S.eyes.map(([ex = 0, ey = 0], i) => r(ex + (i === 0 ? 0 : 1), ey + 2 + (S.eyeArea ? 1 : 0), 1, 1, "#ff8f8f")).join("");
    if ((mood === "needs" || mood === "done") && S.fineMouth) {
      const [mx = 0, my = 0, mw = 2, mh = 1] = S.fineMouth;
      body += `<g>${r(mx / 2, my / 2, mw / 2, mh / 2, "#6b1f2a")}${fade("1;1;0;0", "0.6s")}</g>`;
    } else if (mood === "needs" || mood === "done") {
      const b = S.beak;
      const last = b.y + b.h - 1;
      const lower = S.pal[(S.grid[last] ?? "")[b.x] ?? "k"] ?? EYE;
      body += `<g>${r(b.x, last, b.w, 1, "#6b1f2a")}${r(b.x, last + 1, b.w, 1, lower)}${fade("1;1;0;0", "0.6s")}</g>`;
    }
    if ((mood === "needs" || mood === "onit") && !S.noWings) {
      const c = S.pal[S.wing] ?? GREY;
      const wy = S.wingY;
      const wing = (pts, tips) => pts.map(([x = 0, y = 0]) => r(x, wy + y, 1, 1, c) + r(15 - x, wy + y, 1, 1, c)).join("") + tips.map(([x = 0, y = 0]) => r(x, wy + y, 1, 1, K) + r(15 - x, wy + y, 1, 1, K)).join("");
      body += `<g>${wing([[-1, 0], [-2, -1], [-2, 0], [-3, -2], [-3, -1]], [[-4, -2], [-3, -3]])}${fade("1;0", "0.3s")}</g>`;
      body += `<g opacity="0">${wing([[-1, 0], [-2, 0], [-3, 1], [-2, 1]], [[-4, 1]])}${fade("0;1", "0.3s")}</g>`;
    }
    if (mood === "stretch" && !S.noWings) {
      const c = S.pal[S.wing] ?? GREY;
      const wy = S.wingY;
      const out = [[-1, 0], [-2, -1], [-2, 0], [-3, -1], [-3, -2]].map(([x = 0, y = 0]) => r(x, wy + y, 1, 1, c) + r(15 - x, wy + y, 1, 1, c)).join("") + r(-4, wy - 2, 1, 1, K) + r(19, wy - 2, 1, 1, K);
      body += `<g opacity="0">${out}${fade("0;1;1;0", "2s")}</g>`;
    }
    const m = MOTION[mood] ?? {};
    const bob = m.bob ? steps([0], m.bob) : mood === "pace" ? move("0 0;0 1", "0.4s") : "";
    const walk = eggs > 0 ? "0 0;1 0;2 0;3 0;4 0;3 0;2 0;1 0" : "0 0;3 0;6 0;9 0;12 0;15 0;18 0;21 0;24 0;27 0;24 0;21 0;18 0;15 0;12 0;9 0;6 0;3 0";
    const hop = mood === "pace" ? move(walk, eggs > 0 ? "2.4s" : "5.4s") : mood === "wait" ? move("0 0;0 0;1 0;1 0", "2.4s") : m.x || m.y ? steps(m.x ?? [0], m.y ?? [0]) : "";
    // Things in front of the bird and on the perch move with the scene; signs float over its head and go where it goes.
    let fx = "";
    let over = "";
    const T = topRow(S);
    if (mood === "working") {
      fx += r(OX + 2, 21, 12, 6, "#8b93a1") + r(OX + 3, 22, 10, 4, "#d5dae2") + r(OX + 7, 23, 2, 2, "#f2b630") + `<g>${r(OX + 7, 23, 2, 2, "#ffffff")}${fade("0;1", "0.9s")}</g>` + r(OX + 1, 27, 14, 1, "#6d7584");
      // A spark off the keys at every nod, left then right.
      fx += `<g opacity="0">${sign(SIGNS.spark, OX - 1, 19, "#ffd23f")}${shown([0, 1, 0, 0, 0, 0, 0, 0])}</g>`;
      fx += `<g opacity="0">${sign(SIGNS.spark, OX + 14, 19, "#ffd23f")}${shown([0, 0, 0, 1, 0, 0, 0, 0])}</g>`;
    }
    if (signs && mood === "thinking") {
      // A thought rises from its head: a dot, a bigger dot, then a cloud that fills with dots.
      const cycle = 18;
      const from = (a, b = cycle) => Array.from({ length: cycle }, (_, i) => i >= a && i < b);
      over += `<g opacity="0">${sign(["#"], 12, T - 2, "#ffffff")}${shown(from(0))}</g>`;
      over += `<g opacity="0">${sign(["##", "##"], 13, T - 6, "#ffffff")}${shown(from(3))}</g>`;
      over += `<g opacity="0">${sign(SIGNS.cloud, 4, T - 11, "#ffffff")}${shown(from(6))}</g>`;
      [0, 1, 2].forEach((k) => (over += `<g opacity="0">${r(6 + k * 2, T - 10 + 1, 1, 1, K)}${shown(from(8 + k * 2))}</g>`));
    }
    if (signs && mood === "needs") over += `<g>${sign(SIGNS.bang, 14, T - 9, "#ff9a3c")}${shown([1, 1, 1, 1, 0, 0])}</g>`;
    if (signs && mood === "asleep") {
      // One Z at a time drifts up and away from its head.
      const path = [[0, 0], [0, 0], [0, 0], [1, -1], [1, -1], [1, -1], [1, -2], [1, -2], [1, -2], [2, -3], [2, -3], [2, -3]];
      over += `<g>${sign(SIGNS.z, 11, T - 7, "#9cc9ff")}${move(path.map(([x, y]) => `${x} ${y}`).join(";"), `${(path.length * TICK).toFixed(3)}s`)}${shown(path.map((_, i) => i < path.length - 1))}</g>`;
    }
    if (signs && (mood === "hum" || mood === "done")) {
      const path = [[0, 0], [0, 0], [0, -1], [0, -1], [0, -2], [0, -2], [0, -3], [0, -3]];
      over += `<g>${sign(SIGNS.note, 12, T - 6, "#ffb347")}${move(path.map(([x, y]) => `${x} ${y}`).join(";"), `${(path.length * TICK).toFixed(3)}s`)}${shown(path.map((_, i) => i < path.length - 1))}</g>`;
    }
    if (mood === "wait") fx += `<g>${sign(["#", "#"], OX + 13, OY + 3, "#7cc4ff")}${move("0 0;0 1;0 2;0 3;0 4;0 5", "1.5s")}</g>`;
    if (mood === "waiting") fx += `<g opacity="0">${r(OX + 13, 27, 1, 1, K)}${r(OX + 15, 26, 1, 1, K)}${shown([0, 0, 1, 0, 1, 0, 0, 0])}</g>`;
    if (mood === "peck") {
      fx += r(OX + 7, 27, 1, 1, "#b98a4e");
      fx += `<g>${r(OX + 4, 27, 1, 1, "#b98a4e")}${r(OX + 10, 27, 1, 1, "#b98a4e")}${steps([0], [0, 0, -1, 0, 0, -1, 0, 0, 0, 0])}</g>`;
    }
    if (mood === "catch") fx += `<g>${r(OX + 7, OY - 2, 2, 2, "#e8922a")}${move("0 0;0 -2;0 -4;0 -5;0 -4;0 -2;0 0;0 0", "1.4s")}</g>`;
    if (mood === "failed") fx += glyph(["..#..", ".###.", "#####"], 0, 25, "#6b4a2b") + r(2, 26, 1, 1, "#8d6a45");
    const kids = Math.min(Math.max(helpers, 0), 2);
    for (let i = 0; i < kids; i++) {
      const small = cells(S, 0, 20, () => true) + eyes(S, "open", 0);
      fx += `<g>${move(i === 0 ? "0 0;0 -1;0 0;0 0" : "0 0;0 0;0 -1;0 0", "0.8s")}<g transform="translate(${23 + i * 9} 18) scale(0.5)">${small}</g></g>`;
    }
    const n = Math.min(Math.max(eggs, 0), 4);
    const eggX = kids > 0 ? 24 + kids * 9 : 27;
    for (let i = 0; i < n; i++) {
      const x = eggX + i * 6;
      const whole = fineEgg(x, 22);
      if (mood === "done") fx += `<g>${whole}${move(i % 2 === 0 ? "0 0;0 -1;0 0;0 0" : "0 0;0 0;0 -1;0 0", "0.6s")}</g>`;
      else if (mood === "egg" && i === n - 1) fx += `<g>${whole}${move("0 -2;0 0;0 0;0 0;0 0;0 0", "1.8s")}</g>`;
      else fx += whole;
    }
    if (S.twinkle) {
      // The tips of its crown catch the light one after another; quicker when a chat needs you.
      const beat = mood === "needs" ? "0.9s" : "2.4s";
      const at = ["1;0;0;0;0;0", "0;0;1;0;0;0", "0;0;0;0;1;0"];
      body += S.twinkle.map(([x = 0, y = 0], i) => `<g opacity="0">${r(x / 2, y / 2, 0.5, 0.5, "#ffffff")}${fade(at[i % 3] ?? "1;0", beat)}</g>`).join("");
    }
    return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${SVG_W} ${SVG_H}" shape-rendering="crispEdges">` + (bare ? "" : `<rect width="${SVG_W}" height="${SVG_H}" rx="3" fill="#cfe6f5"/>${r(0, 28, SVG_W, 1, "#6b4f33")}`) + `<g>${hop}<g transform="translate(${OX} ${OY})">${legs}<g>${bob}${body}</g>${over}</g></g>${fx}</svg>`;
  }
  return __toCommonJS(birds_exports);
})();
