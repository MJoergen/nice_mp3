REM player.bas: the player in BASIC, in place of MP3CORE.BIN. Its
REM procedures do what src/core/core.c does, one for each call of the core,
REM and leave its result in YC. Its names start with Y; mp3dec.bas has the
REM others with %. A file plays through channel 2, as the browser uses 1.
REM
REM YI% is 1 for a WAV file, 2 for an MP3 file, and 0 for none. YG% is 1
REM once the samples play, YU% while they pause, and YX% when the last one
REM is in the player's FIFO. YW counts the samples given to it, YD% the
REM times it ran dry, and YH is their rate. YY% is 1 after a failed read,
REM with its message in YE$.
DEF PROCYINIT
 RESTORE @DATA
 REM YO% is the table of a Xing header, and YM% the 16 volumes for GN%
 DIM YO%(99), YM%(15)
 FOR I% = 0 TO 15: READ YM%(I%): NEXT
 @TABLES
 DIM BUF%(8195), MAI%(5000), GRA%(1160), OVL%(575), SYN%(2111), PCM%(1151)
 DIM TMP%(575), CX%(17), ISC%(42), IST%(77)
 DIM GPL%(3), GBV%(3), GGG%(3), GSC%(3), GBT%(3), GMX%(3), GNL%(3), GNS%(3)
 DIM GPF%(3), GSS%(3), GCT%(3), GSI%(3), GSB%(3), GTS%(11), GRC%(11), GSG%(11)
 DIM BMM%(39), BSH%(39), BHB%(39), BUP%(39), MXB%(2), SIZ%(3)
 YC = 0: YI% = 0: YG% = 0: YU% = 0: YX% = 0: YD% = 0: YY% = 0: YE$ = ""
 YW = 0: YH = 1: YS = 1: YK = 0: YZ = 0: YF = 0: YV = 0: YN = 0: YB = 0: YT% = 0
 YP = 0: YL = 0: YA = 1: YJ = 0
 REM each variable has a value before the COMPILE, or its code is slower
 @VARIABLES
 GN% = 65536
 PROCYSTOP
ENDPROC
REM the FIFO emptied, and the player stopped
DEF PROCYRESET
 POKE 0xFFFFFF0C, -2147483648: YG% = 0: YX% = 0
ENDPROC
DEF PROCYSTOP
 DCLOSE#2: YI% = 0: PROCYRESET
ENDPROC
DEF PROCYVOLUME(V)
 GN% = YM%(V)
ENDPROC
DEF PROCYPAUSE(P)
 YU% = P: IF YG% THEN POKE 0xFFFFFF0B, YH * (1 - P)
ENDPROC
REM up to N bytes of the file into BUF% from A on: N% is how many
DEF PROCYREAD(A, N)
 LOCAL E, E$
 E = FE: E$ = EM$: FE = 0: N% = N
 GET#2, BUF%(A), N%
 IF FE THEN YY% = 1: YE$ = EM$: N% = 0
 FE = E: EM$ = E$
ENDPROC
REM the file P$, up to its first samples. YC is their rate, or an error
DEF PROCYOPEN(P$)
 LOCAL R
 PROCYSTOP
 YD% = 0: YW = 0: YU% = 0: YY% = 0: YC = -108
 IF LEN(P$) > 80 THEN ENDPROC
 FE = 0: DOPEN#2, P$
 IF FE THEN YE$ = EM$: YC = -109: ENDPROC
 YZ = LOF(2): PROCYREAD(0, 12): YC = -102
 IF N% = 12 THEN
  IF BUF%(0) = 82 AND BUF%(1) = 73 AND BUF%(2) = 70 AND BUF%(3) = 70 THEN
   YI% = 1: PROCYWAV
  ELSE
   YI% = 2: PROCYMP3
  ENDIF
 ENDIF
 IF YY% THEN YC = -109
 IF YC < 0 THEN R = YC: PROCYSTOP: YC = R
ENDPROC
REM the chunks of a WAV file, up to its samples: YP is the place of the
REM first, YL the bytes left, YA the bytes of one, and YJ how many
DEF PROCYWAV
 LOCAL P, I, N, T, B, F
 IF BUF%(8) <> 87 OR BUF%(9) <> 65 OR BUF%(10) <> 86 OR BUF%(11) <> 69 THEN ENDPROC
 P = 12
 DO
  IF P + 8 > YZ THEN YC = -102 - 3 * F: ENDPROC
  SEEK#2, P: I = BGET(2, 4): N = BGET(2, 4): P = P + 8
  IF N < 0 THEN N = N + 4294967296
  IF I = 0x61746164 THEN EXIT
  IF I = 0x20746D66 THEN
   IF N < 16 OR P + 16 > YZ THEN ENDPROC
   T = BGET(2, 2): NC% = BGET(2, 2): YH = BGET(2, 4): I = BGET(2, 4): I = BGET(2, 2)
   B = BGET(2, 2)
   IF T <> 1 OR (B <> 8 AND B <> 16) OR NC% < 1 OR NC% > 2 THEN YC = -103: ENDPROC
   IF YH < 1000 OR YH > 48000 THEN YC = -104: ENDPROC
   WB% = B / 8: YA = WB% * NC%: F = 1
  ENDIF
  P = P + N + (N MOD 2)
 LOOP
 IF F = 0 THEN ENDPROC
 YP = P: YL = N - (N MOD YA): YJ = YL / YA: BP% = 0: BN% = 0: YC = YH
ENDPROC
REM the first frame of an MP3 file, whose first 12 bytes are in BUF%, after
REM its ID3v2 tag. YF is its place, or that of the next when a Xing or VBRI
REM header is in it, whose place is YV then
DEF PROCYMP3
 LOCAL T, X
 BP% = 0: BN% = N%: PROCTAG: T = BP%
 SEEK#2, T: PROCYREAD(0, 8192): BN% = N%: BP% = 0: FE% = 0: SY% = 0: FF% = 0
 YN = 0: YB = 0: YT% = 0
 IF BN% < 4 THEN ENDPROC
 PROCFIND
 IF FS% = 0 THEN
  IF BUF%(0) = 255 AND BUF%(1) >= 0xF0 AND (BUF%(1) AND 6) > 2 THEN YC = -107
 ENDIF
 IF FS% = 0 THEN ENDPROC
 YH = HZ%: YS = 576 * NG%: YV = T + BP%
 REM the bytes of a frame, without the padding, for the seeks
 YK = FS% - ((A2% >> 1) AND 1)
 IF (A2% AND 0xF0) THEN YK = BRT%(BR% + (A2% >> 4)) * YS / 4 * 1000 / YH
 X = 21: IF M1% THEN X = 36
 IF NC% = 1 THEN X = 13: IF M1% THEN X = 21
 IF (A1% AND 1) = 0 THEN X = X + 2
 X = BP% + X: T = FNYBE(X)
 IF T = 0x58696E67 OR T = 0x496E666F THEN PROCYXING(X + 4) ELSE IF FNYBE(BP% + 36) = 0x56425249 THEN YB = FNYBE(BP% + 46): YN = FNYBE(BP% + 50): T = 0x496E666F
 YF = YV: IF T = 0x58696E67 OR T = 0x496E666F THEN YF = YV + FS%
 SEEK#2, YF: PROCYAGAIN
 YC = YH
ENDPROC
REM a Xing header's frames, bytes, and table, after its flags at X
DEF PROCYXING(X)
 LOCAL F, I
 F = FNYBE(X): X = X + 4
 IF F AND 1 THEN YN = FNYBE(X): X = X + 4
 IF F AND 2 THEN YB = FNYBE(X): X = X + 4
 IF F AND 4 THEN YT% = 1: FOR I = 0 TO 99: YO%(I) = BUF%(X + I): NEXT
ENDPROC
DEF FNYBE(X) = ((BUF%(X) * 256 + BUF%(X + 1)) * 256 + BUF%(X + 2)) * 256 + BUF%(X + 3)
REM the decoder, to start at the next byte that the file gives
DEF PROCYAGAIN
 BP% = 0: BN% = 0: FE% = 0: SY% = 0: FF% = 0: GR% = 9: NG% = 0: EQ% = 0
ENDPROC
REM from second S of the file on. G is the frames that the browser knows.
REM YW is the sample of S, as the frame is found only about
DEF PROCYSEEK(S, G)
 LOCAL F, P, B, N, X, I, A
 YC = -101: IF YI% = 0 THEN ENDPROC
 YC = 0
 IF YI% = 1 THEN
  F = MIN(S * YH, YJ): YW = F: P = YP + F * YA: YL = (YJ - F) * YA: BP% = 0: BN% = 0
 ELSE
  F = INT(S * YH / YS): YW = S * YH: B = YF: IF YN THEN B = YV: G = YN
  N = YB: IF N = 0 THEN N = YZ - B
  IF G = 0 THEN P = YF + INT(F * YK) ELSE P = B + INT(N * F / G)
  IF G > 0 AND F >= G THEN P = YZ
  IF YT% AND F < G THEN
   X = INT(F * 25600 / G): I = INT(X / 256): A = 256: IF I < 99 THEN A = YO%(I + 1)
   P = B + INT((YO%(I) * 256 + (A - YO%(I)) * (X - I * 256)) * N / 65536)
  ENDIF
  PROCYAGAIN
 ENDIF
 SEEK#2, MIN(P, YZ): PROCYRESET
ENDPROC
REM The sound goes on: samples into the FIFO while it has room for a
REM granule, 576, and for 50 ms at most. YC is the second that plays, -1 at
REM the end, once the last sample played, or an error
DEF PROCYPLAY
 LOCAL S, Q
 IF YI% = 0 THEN YC = -101: ENDPROC
 IF YG% THEN IF PEEK(0xFFFFFF0C) AND 0x8000 THEN POKE 0xFFFFFF0C, 0: IF YX% = 0 THEN YD% = YD% + 1
 Q = TI
 DO UNTIL YX%
  IF (PEEK(0xFFFFFF0C) AND 0x1FFF) > 3520 OR TI - Q > 50000 THEN EXIT
  IF YI% = 1 THEN PROCYWSTEP ELSE PROCYMSTEP
  IF YY% THEN YC = -109: ENDPROC
 LOOP
 S = PEEK(0xFFFFFF0C) AND 0x1FFF
 REM the FIFO first, then the rate, then the flag of running dry
 IF YG% = 0 AND YU% = 0 THEN IF S > 3520 OR YX% THEN POKE 0xFFFFFF0B, YH: POKE 0xFFFFFF0C, 0: YG% = 1
 IF YX% AND YG% AND S = 0 THEN YC = -1 ELSE YC = INT((YW - S) / YH)
ENDPROC
REM up to 576 samples of a WAV file
DEF PROCYWSTEP
 IF BP% >= BN% THEN
  PROCYREAD(0, MIN(2048, YL)): BP% = 0: BN% = N% - (N% MOD YA): YL = YL - BN%
  IF BN% = 0 THEN YX% = 1: ENDPROC
 ENDIF
 N% = MIN((BN% - BP%) / YA, 576): YW = YW + N%: PROCYWOUT
ENDPROC
REM the next granule of an MP3 file, and its frame before that
DEF PROCYMSTEP
 IF GR% >= NG% THEN PROCYFRAME: IF GR% >= NG% THEN ENDPROC
 PROCZERO
 FOR CH% = 0 TO NC% - 1
  GI% = GR% * NC% + CH%
  PROCSCALE
  PROCHUFF
  IF UP% THEN PROCUP
 NEXT
 IF IS% THEN GI% = GR% * NC%: PROCINTENS ELSE IF MS% THEN PROCMIDSIDE
 FOR CH% = 0 TO NC% - 1
  GI% = GR% * NC% + CH%
  NB% = 0: IF GMX%(GI%) THEN NB% = 2: IF SR% = 2 THEN NB% = 4
  AB% = 31: IF GNS%(GI%) THEN AB% = NB% - 1: PROCREORDER
  IF AB% > 0 THEN PROCALIAS
  IF NB% > 0 THEN BS% = 0: BE% = NB% - 1: ZW% = 0: PROCLONG
  BS% = NB%: BE% = 31: ZW% = 0: IF GBT%(GI%) = 3 THEN ZW% = 18
  IF GBT%(GI%) = 2 THEN PROCSHORT ELSE PROCLONG
  PROCSIGN
  PROCDCT
  PROCWINDOW
 NEXT
 PROCKEEP
 PROCOUT
 YW = YW + 576: GR% = GR% + 1
 IF GR% >= NG% THEN PROCSAVE: BP% = BP% + FS%
ENDPROC
REM the next frame: GR% is 0 when it has granules to decode
DEF PROCYFRAME
 PROCFILL
 IF FE% = 0 THEN PROCYREAD(BN%, 8192 - BN%): BN% = BN% + N%: IF N% = 0 THEN FE% = 1
 IF YY% THEN ENDPROC
 PROCFIND
 IF FS% = 0 THEN YX% = (FE% = 1): GR% = 9: NG% = 0: ENDPROC
 IF RS% THEN PROCRESET
 PROCSIDE
 IF EQ% THEN SY% = 0: GR% = 9: BP% = BP% + FS%: ENDPROC
 PROCMAIN
 IF OK% THEN GR% = 0: ENDPROC
 GR% = 9: PROCSAVE: BP% = BP% + FS%
ENDPROC
REM N% samples of a WAV file, from BP% on, to the player: compiled
DEF PROCYWOUT
 J% = BP%
 FOR I% = 1 TO N%
  IF WB% = 2 THEN
   A% = (BUF%(J% + 1) << 24) OR (BUF%(J%) << 16): J% = J% + 2: B% = A%
   IF NC% = 2 THEN B% = (BUF%(J% + 1) << 24) OR (BUF%(J%) << 16): J% = J% + 2
  ELSE
   A% = BUF%(J%) - 128: A% = A% << 24: J% = J% + 1: B% = A%
   IF NC% = 2 THEN B% = BUF%(J%) - 128: B% = B% << 24: J% = J% + 1
  ENDIF
  IF GN% <> 65536 THEN A% = MULH(A%, GN%) << 16: B% = MULH(B%, GN%) << 16
  POKE 0xFFFFFF0A, A% OR (B% >> 16)
 NEXT I%
 BP% = J%
ENDPROC
REM YM%: the volumes, 0 to 15, in steps of 3 dB
DATA 0, 548, 776, 1098, 1552, 2194, 3104, 4390
DATA 6208, 8780, 12416, 17560, 24834, 35120, 49668, 65536
