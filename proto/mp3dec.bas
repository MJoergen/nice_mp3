REM mp3dec.bas: a decoder of MPEG Layer III in BASIC, for the COMPILE
REM that README.md proposes. It is src/decoder/mp3dec.c, stage by stage,
REM with the same arithmetic, so its samples are the same to the bit.
REM bascomp.py compiles it with mp3tab.bas, which goes first.
REM
REM MULH(A%, B%) is the high word of the product, and SAR(A%, N%) shifts
REM right with the sign. GET#1, A%(I%), N% reads up to N% bytes, one in
REM each element from A%(I%) on, and sets N% to the bytes read.
REM
REM The file is in BUF%, from BP% to BN%. MAI% has the main data of the
REM frames, GRA% the lines of a granule and then its subbands, 576 for a
REM channel, OVL% the overlap, SYN% the rows of the synthesis, and PCM%
REM the samples, 576 for a channel.
DIM BUF%(8195), MAI%(5000), GRA%(1160), OVL%(575), SYN%(2111), PCM%(1151)
DIM TMP%(575), COS%(17), ISC%(42), IST%(77)
DIM GPL%(3), GBV%(3), GGG%(3), GSC%(3), GBT%(3), GMX%(3), GNL%(3), GNS%(3)
DIM GPF%(3), GSS%(3), GCT%(3), GSI%(3), GSB%(3), GTS%(11), GRC%(11), GSG%(11)
DIM BMM%(39), BSH%(39), BHB%(39), BUP%(39), MXB%(2), SIZ%(3)
REM ---- The frames ----
BP% = 0: BN% = 0: FE% = 0: SY% = 0: FF% = 0: H0% = 0: RS% = 0: NF% = 0: PF% = 0
POKE 0xFFFFFF0C, 0x80000000
N% = 8192: GET#1, BUF%(0), N%
BN% = N%
PROCTAG
DO
 PROCFILL
 IF FE% = 0 THEN
  N% = 8192 - BN%
  GET#1, BUF%(BN%), N%
  BN% = BN% + N%
  IF N% = 0 THEN FE% = 1
 ENDIF
 PROCFIND
 IF FS% = 0 THEN EXIT
 IF RS% <> 0 THEN PROCRESET
 PROCSIDE
 IF ER% = 0 THEN PROCMAIN ELSE SY% = 0: OK% = 0
 IF OK% <> 0 THEN
  FOR GR% = 0 TO NG% - 1
   PROCZERO
   FOR CH% = 0 TO NC% - 1
    GI% = GR% * NC% + CH%
    PROCSCALE
    PROCHUFF
    IF UP% <> 0 THEN PROCUP
   NEXT CH%
   IF IS% <> 0 THEN
    GI% = GR% * NC%
    PROCINTENS
   ELSE
    IF MS% <> 0 THEN PROCMIDSIDE
   ENDIF
   FOR CH% = 0 TO NC% - 1
    GI% = GR% * NC% + CH%
    NB% = 0
    IF GMX%(GI%) <> 0 THEN NB% = 2
    IF SR% = 2 THEN NB% = NB% << 1
    AB% = 31
    IF GNS%(GI%) <> 0 THEN AB% = NB% - 1: PROCREORDER
    IF AB% > 0 THEN PROCALIAS
    IF NB% > 0 THEN BS% = 0: BE% = NB% - 1: ZW% = 0: PROCLONG
    BS% = NB%: BE% = 31: ZW% = 0
    IF GBT%(GI%) = 3 THEN ZW% = 18
    IF GBT%(GI%) = 2 THEN PROCSHORT ELSE PROCLONG
    PROCSIGN
    PROCDCT
    PROCWINDOW
   NEXT CH%
   PROCROWS
   PROCOUT
  NEXT GR%
  REM The player starts with two frames in its FIFO, or at the end
  PF% = PF% + 1
  IF PF% = 2 THEN POKE 0xFFFFFF0B, HZ%
 ENDIF
 IF ER% = 0 THEN PROCSAVE
 NF% = NF% + 1
 BP% = BP% + FS%
LOOP
REM The samples that the player still has, and UN%, whether it ran dry
UN% = PEEK(0xFFFFFF0C) AND 0x8000
IF PF% < 2 THEN POKE 0xFFFFFF0B, HZ%
DO WHILE (PEEK(0xFFFFFF0C) AND 0x1FFF) > 0
LOOP
END
REM An ID3v2 tag at the start: skipped, with the reads that it needs
DEF PROCTAG
 IF BN% >= 10 THEN
  IF BUF%(0) = 0x49 THEN
   IF BUF%(1) = 0x44 THEN
    IF BUF%(2) = 0x33 THEN
     BP% = (BUF%(6) << 21) + (BUF%(7) << 14) + (BUF%(8) << 7) + BUF%(9) + 10
     IF (BUF%(5) AND 16) <> 0 THEN BP% = BP% + 10
    ENDIF
   ENDIF
  ENDIF
 ENDIF
ENDPROC
REM The unread bytes to the start of BUF%, when 5120 or fewer are left.
REM FE% is 2 then, or 0, and 1 at the end of the file. A tag longer than
REM BUF% is dropped a buffer at a time.
DEF PROCFILL
 IF FE% <> 1 THEN
  FE% = 2
  IF BN% - BP% <= 5120 THEN
   FE% = 0
   N% = BN% - BP%
   IF N% <= 0 THEN
    BP% = 0 - N%: BN% = 0
   ELSE
    J% = BP%
    FOR I% = 0 TO N% - 1
     BUF%(I%) = BUF%(J%): J% = J% + 1
    NEXT I%
    BN% = N%: BP% = 0
   ENDIF
  ENDIF
 ENDIF
ENDPROC
REM The next frame: BP% its place, FS% its bytes, or 0 for none, and its
REM header's fields. RS% is 1 when the stream starts again there.
DEF PROCFIND
 RS% = 0: FS% = 0: X0% = BP%
 IF SY% = 0 THEN RS% = 1: FF% = 0
 DO
  IF BP% + 4 > BN% THEN EXIT
  VA% = 0
  IF BUF%(BP%) = 255 THEN
   A1% = BUF%(BP% + 1): A2% = BUF%(BP% + 2): A3% = BUF%(BP% + 3)
   IF (A1% AND 0xF0) = 0xF0 THEN VA% = 1
   IF (A1% AND 0xFE) = 0xE2 THEN VA% = 1
   IF (A1% AND 6) <> 2 THEN VA% = 0
   IF (A2% >> 4) = 15 THEN VA% = 0
   IF (A2% AND 12) = 12 THEN VA% = 0
   IF SY% <> 0 THEN
    IF ((A1% XOR H1%) AND 0xFE) <> 0 THEN VA% = 0
    IF ((A2% XOR H2%) AND 0x0C) <> 0 THEN VA% = 0
    IF (A2% AND 0xF0) = 0 THEN
     IF (H2% AND 0xF0) <> 0 THEN VA% = 0
    ELSE
     IF (H2% AND 0xF0) = 0 THEN VA% = 0
    ENDIF
   ENDIF
  ENDIF
  IF VA% <> 0 THEN
   HZ% = 44100
   IF (A2% AND 12) = 4 THEN HZ% = 48000
   IF (A2% AND 12) = 8 THEN HZ% = 32000
   SM% = 144000: BR% = 15
   IF (A1% AND 8) = 0 THEN HZ% = HZ% >> 1: SM% = 72000: BR% = 0
   IF (A1% AND 16) = 0 THEN HZ% = HZ% >> 1
   SM% = SM% << 1
   IF (A2% AND 0xF0) = 0 THEN
    IF FF% = 0 THEN
     REM Free format: the distance to the next two headers like this one
     K% = 4
     DO
      IF K% >= 2304 THEN EXIT
      IF BP% + K% + K% >= BN% - 4 THEN EXIT
      IF BUF%(BP% + K%) = 255 THEN
       Y% = BP% + K%: J% = 0
       DO
        IF Y% + 4 > BN% THEN J% = 9: EXIT
        IF BUF%(Y%) <> 255 THEN J% = 9: EXIT
        IF ((BUF%(Y% + 1) XOR A1%) AND 0xFE) <> 0 THEN J% = 9: EXIT
        IF ((BUF%(Y% + 2) XOR A2%) AND 0xFC) <> 0 THEN J% = 9: EXIT
        J% = J% + 1
        IF J% = 2 THEN EXIT
        FB% = K% - ((A2% >> 1) AND 1)
        Y% = Y% + FB% + ((BUF%(Y% + 2) >> 1) AND 1)
       LOOP
       IF J% = 2 THEN FF% = FB%: EXIT
      ENDIF
      K% = K% + 1
     LOOP
    ENDIF
   ENDIF
   REM The headers after it: one, or ten for the first frame
   Y% = BP%: K% = 0: OK% = 0: B2% = A2%
   DO
    FB% = FF%
    IF (B2% AND 0xF0) <> 0 THEN FB% = BRT%(BR% + (B2% >> 4)) * SM% DIV HZ%
    IF FB% = 0 THEN EXIT
    FB% = FB% + ((B2% >> 1) AND 1)
    IF K% = 0 THEN FS% = FB%
    Y% = Y% + FB%
    IF Y% + 4 > BN% THEN
     IF K% > 0 THEN OK% = 1
     IF Y% = BN% THEN
      IF SY% <> 0 THEN OK% = 1
      IF BP% = X0% THEN OK% = 1
     ENDIF
     EXIT
    ENDIF
    B2% = BUF%(Y% + 2)
    IF SY% = 0 THEN
     IF BUF%(Y%) + BUF%(Y% + 1) + B2% + BUF%(Y% + 3) = 0 THEN
      IF K% > 0 THEN OK% = 1
      EXIT
     ENDIF
     IF BN% - Y% = 128 THEN
      IF BUF%(Y%) = 0x54 THEN
       IF K% > 0 THEN OK% = 1
       EXIT
      ENDIF
     ENDIF
    ENDIF
    IF BUF%(Y%) <> 255 THEN EXIT
    IF ((BUF%(Y% + 1) XOR A1%) AND 0xFE) <> 0 THEN EXIT
    IF ((B2% XOR A2%) AND 0x0C) <> 0 THEN EXIT
    IF (B2% >> 4) = 15 THEN EXIT
    IF (B2% AND 0xF0) = 0 THEN
     IF (A2% AND 0xF0) <> 0 THEN EXIT
    ELSE
     IF (A2% AND 0xF0) = 0 THEN EXIT
    ENDIF
    K% = K% + 1
    IF K% = 10 THEN OK% = 1: EXIT
    IF SY% <> 0 THEN OK% = 1: EXIT
   LOOP
   IF OK% <> 0 THEN EXIT
  ENDIF
  FS% = 0: FF% = 0
  IF SY% <> 0 THEN
   SY% = 0: RS% = 1
  ELSE
   BP% = BP% + 1
  ENDIF
 LOOP
 IF FS% <> 0 THEN
  SY% = 1: H1% = A1%: H2% = A2%: H3% = A3%
  M1% = A1% AND 8: NG% = 1
  IF M1% <> 0 THEN NG% = 2
  NC% = 2
  IF (A3% AND 0xC0) = 0xC0 THEN NC% = 1
  SR% = ((A2% >> 2) AND 3) + (((A1% >> 3) AND 1) + ((A1% >> 4) AND 1)) * 3
  MJ% = A3% AND 0x20: IS% = A3% AND 0x10
  MS% = 0
  IF (A3% AND 0xE0) = 0x60 THEN MS% = 1
 ENDIF
ENDPROC
REM A new stream: no overlap, no rows, and no main data
DEF PROCRESET
 FOR I% = 0 TO 575: OVL%(I%) = 0: NEXT I%
 FOR I% = 0 TO 2111: SYN%(I%) = 0: NEXT I%
 MR% = 0
ENDPROC
REM The side information. ER% is 1 when it is bad. MB% is where the main
REM data begins, in bytes before the frame, and MF% the frame's first byte
REM of it.
DEF PROCSIDE
 ER% = 0: P% = (BP% + 4) << 3
 FOR I% = 0 TO 77: IST%(I%) = 0: NEXT I%
 IF (A1% AND 1) = 0 THEN P% = P% + 16
 G% = NC%
 IF M1% <> 0 THEN
  G% = NC% << 1
  W% = P% >> 3
  MB% = (BUF%(W%) << 24) OR (BUF%(W% + 1) << 16) OR (BUF%(W% + 2) << 8) OR BUF%(W% + 3)
  MB% = (MB% << (P% AND 7)) >> 23: P% = P% + 9
  L% = 7 + G%
  W% = P% >> 3
  SI% = (BUF%(W%) << 24) OR (BUF%(W% + 1) << 16) OR (BUF%(W% + 2) << 8) OR BUF%(W% + 3)
  SI% = (SI% << (P% AND 7)) >> (32 - L%): P% = P% + L%
 ELSE
  L% = 8 + G%: SI% = 0
  W% = P% >> 3
  MB% = (BUF%(W%) << 24) OR (BUF%(W% + 1) << 16) OR (BUF%(W% + 2) << 8) OR BUF%(W% + 3)
  MB% = (MB% << (P% AND 7)) >> (32 - L%): P% = P% + L%
  MB% = MB% >> G%
 ENDIF
 SR% = SR% - 1
 IF SR% < 0 THEN SR% = 0
 S% = 0
 FOR I% = 0 TO G% - 1
  IF NC% = 1 THEN SI% = SI% << 4
  W% = P% >> 3
  V% = (BUF%(W%) << 24) OR (BUF%(W% + 1) << 16) OR (BUF%(W% + 2) << 8) OR BUF%(W% + 3)
  V% = (V% << (P% AND 7)) >> 11: P% = P% + 21
  GPL%(I%) = V% >> 9: S% = S% + (V% >> 9)
  GBV%(I%) = V% AND 511
  IF (V% AND 511) > 288 THEN ER% = 1
  L% = 17
  IF M1% <> 0 THEN L% = 12
  W% = P% >> 3
  V% = (BUF%(W%) << 24) OR (BUF%(W% + 1) << 16) OR (BUF%(W% + 2) << 8) OR BUF%(W% + 3)
  V% = (V% << (P% AND 7)) >> (32 - L%): P% = P% + L%
  GGG%(I%) = V% >> (L% - 8)
  C% = V% AND ((1 << (L% - 8)) - 1)
  GSC%(I%) = C%
  W% = P% >> 3
  V% = (BUF%(W%) << 24) OR (BUF%(W% + 1) << 16) OR (BUF%(W% + 2) << 8) OR BUF%(W% + 3)
  V% = (V% << (P% AND 7)) >> 9: P% = P% + 23
  J% = I% * 3
  GSB%(I%) = SR% * 23: GNL%(I%) = 22: GNS%(I%) = 0: GMX%(I%) = 0
  IF V% >= 0x400000 THEN
   T% = (V% >> 20) AND 3
   IF T% = 0 THEN ER% = 1
   GBT%(I%) = T%
   GRC%(J%) = 7: GRC%(J% + 1) = 255: GRC%(J% + 2) = 255
   GMX%(I%) = (V% >> 19) AND 1
   IF T% = 2 THEN
    SI% = SI% AND 0x0F0F
    IF (V% AND 0x80000) = 0 THEN
     GRC%(J%) = 8: GSB%(I%) = 184 + SR% * 40: GNL%(I%) = 0: GNS%(I%) = 39
    ELSE
     GSB%(I%) = 504 + SR% * 40: GNL%(I%) = 6: GNS%(I%) = 30
     IF M1% <> 0 THEN GNL%(I%) = 8
    ENDIF
   ENDIF
   GTS%(J%) = (V% >> 14) AND 31: GTS%(J% + 1) = (V% >> 9) AND 31: GTS%(J% + 2) = 0
   GSG%(J%) = (V% >> 6) AND 7: GSG%(J% + 1) = (V% >> 3) AND 7: GSG%(J% + 2) = V% AND 7
  ELSE
   GBT%(I%) = 0
   GTS%(J%) = (V% >> 17) AND 31: GTS%(J% + 1) = (V% >> 12) AND 31: GTS%(J% + 2) = (V% >> 7) AND 31
   GRC%(J%) = (V% >> 3) AND 15: GRC%(J% + 1) = V% AND 7: GRC%(J% + 2) = 255
  ENDIF
  GPF%(I%) = 0
  IF M1% = 0 THEN
   IF C% >= 500 THEN GPF%(I%) = 1
  ELSE
   W% = P% >> 3
   V% = (BUF%(W%) << 24) OR (BUF%(W% + 1) << 16) OR (BUF%(W% + 2) << 8) OR BUF%(W% + 3)
   V% = (V% << (P% AND 7)) >> 31: P% = P% + 1
   GPF%(I%) = V%
  ENDIF
  W% = P% >> 3
  V% = (BUF%(W%) << 24) OR (BUF%(W% + 1) << 16) OR (BUF%(W% + 2) << 8) OR BUF%(W% + 3)
  V% = (V% << (P% AND 7)) >> 30: P% = P% + 2
  GSS%(I%) = V% >> 1: GCT%(I%) = V% AND 1
  GSI%(I%) = (SI% >> 12) AND 15
  SI% = SI% << 4
 NEXT I%
 IF S% + P% > ((BP% + FS% + MB%) << 3) THEN ER% = 1
 MF% = P% >> 3
ENDPROC
REM The frame's main data goes after the MR% bytes that are left in MAI%,
REM with 8 zeros after it, as the Huffman decoder reads ahead. OK% is 0
REM when bytes before the frame are missing. P% is then the first bit.
DEF PROCMAIN
 N% = BP% + FS% - MF%: J% = MR%
 FOR I% = MF% TO BP% + FS% - 1
  MAI%(J%) = BUF%(I%): J% = J% + 1
 NEXT I%
 FOR I% = 0 TO 7: MAI%(J% + I%) = 0: NEXT I%
 OK% = 0: P% = 0
 IF MR% >= MB% THEN OK% = 1
 IF MR% > MB% THEN P% = (MR% - MB%) << 3
 ME% = J%
ENDPROC
REM The last 511 bytes that no granule took go to the start of MAI%
DEF PROCSAVE
 J% = (P% + 7) >> 3
 IF ME% - J% > 511 THEN J% = ME% - 511
 MR% = ME% - J%
 IF MR% < 0 THEN MR% = 0
 FOR I% = 0 TO MR% - 1
  MAI%(I%) = MAI%(J%): J% = J% + 1
 NEXT I%
ENDPROC
DEF PROCZERO
 FOR I% = 0 TO 1144 STEP 8
  GRA%(I%) = 0: GRA%(I% + 1) = 0: GRA%(I% + 2) = 0: GRA%(I% + 3) = 0
  GRA%(I% + 4) = 0: GRA%(I% + 5) = 0: GRA%(I% + 6) = 0: GRA%(I% + 7) = 0
 NEXT I%
ENDPROC
REM ---- The scale factors ----
REM Of the granule and channel GI%. LI% is the bit where its part ends.
REM Each band gets BMM%, a mantissa, and BSH%, BHB%, and BUP%, shifts, as
REM the C's band_scale_t. UP% is not 0 when a band has a BUP%.
DEF PROCSCALE
 LI% = P% + GPL%(GI%)
 NL% = GNL%(GI%): NS% = GNS%(GI%): Q% = 0
 IF NS% > 0 THEN Q% = 28
 IF NL% = 0 THEN Q% = 56
 F% = GSI%(GI%): C% = GSC%(GI%)
 IF M1% <> 0 THEN
  S% = SCD%(C%)
  SIZ%(0) = S% >> 2: SIZ%(1) = S% >> 2: SIZ%(2) = S% AND 3: SIZ%(3) = S% AND 3
 ELSE
  K% = 0
  IF IS% <> 0 THEN
   IF CH% <> 0 THEN K% = 12: C% = C% >> 1
  ENDIF
  DO
   D% = 1
   FOR I% = 3 TO 0 STEP -1
    S% = C% DIV D%: T% = SMD%(K% + I%)
    SIZ%(I%) = S% - (S% DIV T%) * T%
    D% = D% * T%
   NEXT I%
   C% = C% - D%: K% = K% + 4
  LOOP WHILE C% >= 0
  Q% = Q% + K%
  F% = -16
 ENDIF
 K% = 0: J% = CH% * 39
 I% = 0
 DO WHILE I% < 4
  CN% = PAR%(Q% + I%)
  IF CN% = 0 THEN EXIT
  L% = SIZ%(I%): T% = 0
  IF (F% AND 8) <> 0 THEN T% = 1
  IF T% = 0 THEN
   IF L% = 0 THEN
    FOR X% = 1 TO CN%
     ISC%(K%) = 0: IST%(J%) = 0: K% = K% + 1: J% = J% + 1
    NEXT X%
   ELSE
    D% = -1
    IF F% < 0 THEN D% = (1 << L%) - 1
    FOR X% = 1 TO CN%
     W% = P% >> 3
     S% = (MAI%(W%) << 24) OR (MAI%(W% + 1) << 16) OR (MAI%(W% + 2) << 8) OR MAI%(W% + 3)
     S% = (S% << (P% AND 7)) >> (32 - L%): P% = P% + L%
     ISC%(K%) = S%
     IF S% = D% THEN S% = 255
     IST%(J%) = S%: K% = K% + 1: J% = J% + 1
    NEXT X%
   ENDIF
  ELSE
   FOR X% = 1 TO CN%
    ISC%(K%) = IST%(J%): K% = K% + 1: J% = J% + 1
   NEXT X%
  ENDIF
  F% = F% << 1: I% = I% + 1
 LOOP
 ISC%(K%) = 0: ISC%(K% + 1) = 0: ISC%(K% + 2) = 0
 SS% = GSS%(GI%) + 1
 IF NS% > 0 THEN
  L% = 3 - SS%: J% = GI% * 3
  A% = GSG%(J%) << L%: B% = GSG%(J% + 1) << L%: C% = GSG%(J% + 2) << L%
  FOR I% = NL% TO NL% + NS% - 1 STEP 3
   ISC%(I%) = ISC%(I%) + A%: ISC%(I% + 1) = ISC%(I% + 1) + B%: ISC%(I% + 2) = ISC%(I% + 2) + C%
  NEXT I%
 ELSE
  IF GPF%(GI%) <> 0 THEN
   FOR I% = 0 TO 9: ISC%(I% + 11) = ISC%(I% + 11) + PRE%(I%): NEXT I%
  ENDIF
 ENDIF
 G% = GGG%(GI%) - 214
 IF MS% <> 0 THEN G% = G% - 2
 UP% = 0
 FOR I% = 0 TO NL% + NS% - 1
  E% = G% - (ISC%(I%) << SS%)
  Q% = SAR(E%, 2) + 3
  IF Q% > 0 THEN
   IF Q% > 30 THEN Q% = 30
   BMM%(I%) = P2Q%(E% AND 3): BSH%(I%) = 0: BHB%(I%) = -12: BUP%(I%) = Q%
   UP% = 1
  ELSE
   IF Q% <= -42 THEN
    Q% = -42: BMM%(I%) = 0
   ELSE
    BMM%(I%) = P2Q%(E% AND 3)
   ENDIF
   BHB%(I%) = 0 - Q% - 12: BUP%(I%) = 0
   IF Q% < -31 THEN Q% = -31
   BSH%(I%) = 0 - Q%
  ENDIF
 NEXT I%
ENDPROC
REM ---- The Huffman codes ----
REM C% has the next bits from bit 31 on, and B% counts those taken, less
REM 8: from 0 on a byte goes in. Q% is the next byte.
DEF PROCHUFF
 Q% = P% >> 3
 C% = (MAI%(Q%) << 24) OR (MAI%(Q% + 1) << 16) OR (MAI%(Q% + 2) << 8) OR MAI%(Q% + 3)
 C% = C% << (P% AND 7): B% = (P% AND 7) - 8: Q% = Q% + 4
 O% = CH% * 576: V% = GBV%(GI%): R% = GI% * 3: J% = GSB%(GI%): BD% = 0
 MM% = 0: SH% = 0
 DO WHILE V% > 0
  T% = GTS%(R%): Z% = GRC%(R%): R% = R% + 1
  K% = HTB%(T%): LB% = HLB%(T%): LX% = 0
  IF LB% > 0 THEN LX% = 1
  DO
   N% = SFB%(J%) >> 1: J% = J% + 1
   MM% = BMM%(BD%): SH% = BSH%(BD%): HB% = BHB%(BD%): BD% = BD% + 1
   M% = N%
   IF M% > V% THEN M% = V%
   FOR I% = O% TO O% + M% + M% - 2 STEP 2
    E% = HUF%(K% + (C% >> 27))
    IF E% < 0 THEN
     W% = 5
     DO
      C% = C% << W%: B% = B% + W%
      E% = 0 - E%: W% = E% AND 7
      E% = HUF%((E% >> 3) + (C% >> (32 - W%)))
     LOOP WHILE E% < 0
    ENDIF
    W% = E% >> 8
    C% = C% << W%: B% = B% + W%
    U% = E% AND 15
    IF U% > 0 THEN
     IF U% + LX% < 16 THEN
      GRA%(I%) = SAR(MULH(P25%(U% + ((C% >> 27) AND 16)), MM%), SH%)
     ELSE
      X% = 15 + (C% >> (32 - LB%)): C% = C% << LB%: B% = B% + LB%
      DO WHILE B% >= 0
       C% = C% OR (MAI%(Q%) << B%): Q% = Q% + 1: B% = B% - 8
      LOOP
      IF X% < 256 THEN
       Y% = P13%(X%)
      ELSE
       S% = 1
       DO WHILE (X% >> S%) >= 256: S% = S% + 1: LOOP
       W% = X% >> S%
       Y% = P13%(W%) + MULH((P13%(W% + 1) - P13%(W%)) << 1, (X% << (32 - S%)) >> 1)
       Y% = MULH(Y% << 7, CBR%(S%))
       IF CBE%(S%) >= 5 THEN Y% = Y% << (CBE%(S%) - 5) ELSE Y% = Y% >> (5 - CBE%(S%))
      ENDIF
      Y% = MULH(Y%, MM%)
      IF HB% >= 0 THEN
       Y% = SAR(Y%, HB%)
      ELSE
       S% = 0 - HB%
       IF Y% > (0x7FFFFFFF >> S%) THEN Y% = 0x7FFFFFFF ELSE Y% = Y% << S%
      ENDIF
      IF C% < 0 THEN Y% = 0 - Y%
      GRA%(I%) = Y%
     ENDIF
     C% = C% << 1: B% = B% + 1
    ENDIF
    U% = (E% >> 4) AND 15
    IF U% > 0 THEN
     IF U% + LX% < 16 THEN
      GRA%(I% + 1) = SAR(MULH(P25%(U% + ((C% >> 27) AND 16)), MM%), SH%)
     ELSE
      X% = 15 + (C% >> (32 - LB%)): C% = C% << LB%: B% = B% + LB%
      DO WHILE B% >= 0
       C% = C% OR (MAI%(Q%) << B%): Q% = Q% + 1: B% = B% - 8
      LOOP
      IF X% < 256 THEN
       Y% = P13%(X%)
      ELSE
       S% = 1
       DO WHILE (X% >> S%) >= 256: S% = S% + 1: LOOP
       W% = X% >> S%
       Y% = P13%(W%) + MULH((P13%(W% + 1) - P13%(W%)) << 1, (X% << (32 - S%)) >> 1)
       Y% = MULH(Y% << 7, CBR%(S%))
       IF CBE%(S%) >= 5 THEN Y% = Y% << (CBE%(S%) - 5) ELSE Y% = Y% >> (5 - CBE%(S%))
      ENDIF
      Y% = MULH(Y%, MM%)
      IF HB% >= 0 THEN
       Y% = SAR(Y%, HB%)
      ELSE
       S% = 0 - HB%
       IF Y% > (0x7FFFFFFF >> S%) THEN Y% = 0x7FFFFFFF ELSE Y% = Y% << S%
      ENDIF
      IF C% < 0 THEN Y% = 0 - Y%
      GRA%(I% + 1) = Y%
     ENDIF
     C% = C% << 1: B% = B% + 1
    ENDIF
    DO WHILE B% >= 0
     C% = C% OR (MAI%(Q%) << B%): Q% = Q% + 1: B% = B% - 8
    LOOP
   NEXT I%
   O% = O% + M% + M%
   V% = V% - N%
   IF V% <= 0 THEN EXIT
   Z% = Z% - 1
  LOOP WHILE Z% >= 0
 LOOP
 REM The lines of -1, 0, and 1, four a code, up to the bit LI%
 Y% = SAR(MULH(P25%(1), MM%), SH%)
 N% = 1 - V%: K% = 0
 IF GCT%(GI%) <> 0 THEN K% = 28
 DO
  E% = QUA%(K% + (C% >> 28))
  IF (E% AND 8) = 0 THEN E% = QUA%(K% + (E% >> 3) + ((C% << 4) >> (32 - (E% AND 3))))
  W% = E% AND 7
  C% = C% << W%: B% = B% + W%
  IF (Q% << 3) - 24 + B% > LI% THEN EXIT
  N% = N% - 1
  IF N% = 0 THEN
   N% = SFB%(J%) >> 1: J% = J% + 1
   IF N% = 0 THEN EXIT
   Y% = SAR(MULH(P25%(1), BMM%(BD%)), BSH%(BD%)): BD% = BD% + 1
  ENDIF
  IF (E% AND 128) <> 0 THEN
   IF C% < 0 THEN GRA%(O%) = 0 - Y% ELSE GRA%(O%) = Y%
   C% = C% << 1: B% = B% + 1
  ENDIF
  IF (E% AND 64) <> 0 THEN
   IF C% < 0 THEN GRA%(O% + 1) = 0 - Y% ELSE GRA%(O% + 1) = Y%
   C% = C% << 1: B% = B% + 1
  ENDIF
  N% = N% - 1
  IF N% = 0 THEN
   N% = SFB%(J%) >> 1: J% = J% + 1
   IF N% = 0 THEN EXIT
   Y% = SAR(MULH(P25%(1), BMM%(BD%)), BSH%(BD%)): BD% = BD% + 1
  ENDIF
  IF (E% AND 32) <> 0 THEN
   IF C% < 0 THEN GRA%(O% + 2) = 0 - Y% ELSE GRA%(O% + 2) = Y%
   C% = C% << 1: B% = B% + 1
  ENDIF
  IF (E% AND 16) <> 0 THEN
   IF C% < 0 THEN GRA%(O% + 3) = 0 - Y% ELSE GRA%(O% + 3) = Y%
   C% = C% << 1: B% = B% + 1
  ENDIF
  DO WHILE B% >= 0
   C% = C% OR (MAI%(Q%) << B%): Q% = Q% + 1: B% = B% - 8
  LOOP
  O% = O% + 4
 LOOP
 P% = LI%
ENDPROC
REM The bands of a scale above 2^-2, shifted left, up to the largest word
DEF PROCUP
 X% = CH% * 576: J% = GSB%(GI%): K% = 0
 DO WHILE SFB%(J%) > 0
  S% = BUP%(K%): N% = SFB%(J%)
  IF S% > 0 THEN
   L% = 0x7FFFFFFF >> S%
   FOR I% = X% TO X% + N% - 1
    V% = GRA%(I%)
    IF V% > L% THEN
     V% = 0x7FFFFFFF
    ELSE
     IF V% < 0 - L% THEN V% = -0x7FFFFFFF ELSE V% = V% << S%
    ENDIF
    GRA%(I%) = V%
   NEXT I%
  ENDIF
  X% = X% + N%: J% = J% + 1: K% = K% + 1
 LOOP
ENDPROC
REM ---- Stereo ----
DEF PROCMIDSIDE
 FOR I% = 0 TO 572 STEP 4
  A% = GRA%(I%): B% = GRA%(I% + 576): GRA%(I%) = A% + B%: GRA%(I% + 576) = A% - B%
  A% = GRA%(I% + 1): B% = GRA%(I% + 577): GRA%(I% + 1) = A% + B%: GRA%(I% + 577) = A% - B%
  A% = GRA%(I% + 2): B% = GRA%(I% + 578): GRA%(I% + 2) = A% + B%: GRA%(I% + 578) = A% - B%
  A% = GRA%(I% + 3): B% = GRA%(I% + 579): GRA%(I% + 3) = A% + B%: GRA%(I% + 579) = A% - B%
 NEXT I%
ENDPROC
REM Intensity stereo of the granule GI%, with mid/side in the other bands
DEF PROCINTENS
 SB% = GSB%(GI%): NS% = GNL%(GI%) + GNS%(GI%)
 MXB%(0) = -1: MXB%(1) = -1: MXB%(2) = -1
 X% = 576: B% = 0
 FOR I% = 0 TO NS% - 1
  N% = SFB%(SB% + I%): K% = 0
  FOR J% = X% TO X% + N% - 1
   IF GRA%(J%) <> 0 THEN K% = 1
  NEXT J%
  IF K% <> 0 THEN MXB%(B%) = I%
  B% = B% + 1
  IF B% = 3 THEN B% = 0
  X% = X% + N%
 NEXT I%
 IF GNL%(GI%) > 0 THEN
  K% = MXB%(0)
  IF MXB%(1) > K% THEN K% = MXB%(1)
  IF MXB%(2) > K% THEN K% = MXB%(2)
  MXB%(0) = K%: MXB%(1) = K%: MXB%(2) = K%
 ENDIF
 K% = 1
 IF GNS%(GI%) > 0 THEN K% = 3
 FOR I% = 0 TO K% - 1
  T% = NS% - K% + I%: V% = 0
  IF M1% <> 0 THEN V% = 3
  IF MXB%(I%) < T% - K% THEN V% = IST%(39 + T% - K%)
  IST%(39 + T%) = V%
 NEXT I%
 MP% = 64
 IF M1% <> 0 THEN MP% = 7
 S% = GSC%(GI% + 1) AND 1
 X% = 0: B% = 0
 FOR I% = 0 TO NS% - 1
  N% = SFB%(SB% + I%): V% = IST%(39 + I%): K% = 0
  IF I% > MXB%(B%) THEN K% = 1
  IF V% >= MP% THEN K% = 0
  IF K% <> 0 THEN
   IF M1% <> 0 THEN
    T% = V% + V%
    IF MJ% <> 0 THEN T% = T% + 14
    L% = PAN%(T%): R% = PAN%(T% + 1)
   ELSE
    T% = ((V% + 1) >> 1) << S%
    R% = P2N%(T% AND 3) >> (T% >> 2)
    IF (T% >> 2) > 30 THEN R% = 0
    L% = 0x40000000
    IF (V% AND 1) <> 0 THEN L% = R%: R% = 0x40000000
    IF MJ% <> 0 THEN L% = MULH(L%, 1518500250) << 2: R% = MULH(R%, 1518500250) << 2
   ENDIF
   FOR J% = X% TO X% + N% - 1
    GRA%(J% + 576) = MULH(GRA%(J%), R%) << 2
    GRA%(J%) = MULH(GRA%(J%), L%) << 2
   NEXT J%
  ELSE
   IF MJ% <> 0 THEN
    FOR J% = X% TO X% + N% - 1
     U% = GRA%(J%): W% = GRA%(J% + 576)
     GRA%(J%) = U% + W%: GRA%(J% + 576) = U% - W%
    NEXT J%
   ENDIF
  ENDIF
  X% = X% + N%: B% = B% + 1
  IF B% = 3 THEN B% = 0
 NEXT I%
ENDPROC
REM ---- The IMDCT ----
REM The short blocks' lines, from three windows after another to a line of
REM each in turn
DEF PROCREORDER
 X% = CH% * 576 + NB% * 18: Y% = X%: K% = 0: J% = GSB%(GI%) + GNL%(GI%)
 DO WHILE SFB%(J%) > 0
  N% = SFB%(J%): J% = J% + 3
  FOR I% = X% TO X% + N% - 1
   TMP%(K%) = GRA%(I%): TMP%(K% + 1) = GRA%(I% + N%): TMP%(K% + 2) = GRA%(I% + N% + N%)
   K% = K% + 3
  NEXT I%
  X% = X% + N% + N% + N%
 LOOP
 FOR I% = 0 TO K% - 1
  GRA%(Y%) = TMP%(I%): Y% = Y% + 1
 NEXT I%
ENDPROC
REM The butterflies between AB% + 1 subbands
DEF PROCALIAS
 Z% = CH% * 576 + 18
 FOR X% = Z% TO Z% + AB% * 18 - 18 STEP 18
  U% = GRA%(X%): D% = GRA%(X% - 1)
  GRA%(X%) = (MULH(U%, 0x6dc2540d) - MULH(D%, 0x41daff40)) << 1
  GRA%(X% - 1) = (MULH(U%, 0x41daff40) + MULH(D%, 0x6dc2540d)) << 1
  U% = GRA%(X% + 1): D% = GRA%(X% - 2)
  GRA%(X% + 1) = (MULH(U%, 0x70dcebff) - MULH(D%, 0x3c61b694)) << 1
  GRA%(X% - 2) = (MULH(U%, 0x3c61b694) + MULH(D%, 0x70dcebff)) << 1
  U% = GRA%(X% + 2): D% = GRA%(X% - 3)
  GRA%(X% + 2) = (MULH(U%, 0x798d6e7e) - MULH(D%, 0x281cc096)) << 1
  GRA%(X% - 3) = (MULH(U%, 0x281cc096) + MULH(D%, 0x798d6e7e)) << 1
  U% = GRA%(X% + 3): D% = GRA%(X% - 4)
  GRA%(X% + 3) = (MULH(U%, 0x7ddd40a3) - MULH(D%, 0x1748ee86)) << 1
  GRA%(X% - 4) = (MULH(U%, 0x1748ee86) + MULH(D%, 0x7ddd40a3)) << 1
  U% = GRA%(X% + 4): D% = GRA%(X% - 5)
  GRA%(X% + 4) = (MULH(U%, 0x7f6d20c0) - MULH(D%, 0xc1b01cf)) << 1
  GRA%(X% - 5) = (MULH(U%, 0xc1b01cf) + MULH(D%, 0x7f6d20c0)) << 1
  U% = GRA%(X% + 5): D% = GRA%(X% - 6)
  GRA%(X% + 5) = (MULH(U%, 0x7fe47e44) - MULH(D%, 0x53e5c31)) << 1
  GRA%(X% - 6) = (MULH(U%, 0x53e5c31) + MULH(D%, 0x7fe47e44)) << 1
  U% = GRA%(X% + 6): D% = GRA%(X% - 7)
  GRA%(X% + 6) = (MULH(U%, 0x7ffcb26e) - MULH(D%, 0x1d14227)) << 1
  GRA%(X% - 7) = (MULH(U%, 0x1d14227) + MULH(D%, 0x7ffcb26e)) << 1
  U% = GRA%(X% + 7): D% = GRA%(X% - 8)
  GRA%(X% + 7) = (MULH(U%, 0x7fffc69f) - MULH(D%, 0x793d99)) << 1
  GRA%(X% - 8) = (MULH(U%, 0x793d99) + MULH(D%, 0x7fffc69f)) << 1
 NEXT X%
ENDPROC
REM The subbands BS% to BE% of long blocks, with the window at ZW% of MDW%.
REM COS% has the sums, and then the differences from 9 on.
DEF PROCLONG
 X% = CH% * 576 + BS% * 18: Y% = CH% * 288 + BS% * 9: Z% = ZW%
 FOR I% = BS% TO BE%
  COS%(0) = 0 - GRA%(X%): COS%(9) = GRA%(X% + 17)
  A% = GRA%(X% + 1): B% = GRA%(X% + 2): COS%(17) = A% - B%: COS%(1) = A% + B%
  A% = GRA%(X% + 3): B% = GRA%(X% + 4): COS%(16) = B% - A%: COS%(2) = 0 - (A% + B%)
  A% = GRA%(X% + 5): B% = GRA%(X% + 6): COS%(15) = A% - B%: COS%(3) = A% + B%
  A% = GRA%(X% + 7): B% = GRA%(X% + 8): COS%(14) = B% - A%: COS%(4) = 0 - (A% + B%)
  A% = GRA%(X% + 9): B% = GRA%(X% + 10): COS%(13) = A% - B%: COS%(5) = A% + B%
  A% = GRA%(X% + 11): B% = GRA%(X% + 12): COS%(12) = B% - A%: COS%(6) = 0 - (A% + B%)
  A% = GRA%(X% + 13): B% = GRA%(X% + 14): COS%(11) = A% - B%: COS%(7) = A% + B%
  A% = GRA%(X% + 15): B% = GRA%(X% + 16): COS%(10) = B% - A%: COS%(8) = 0 - (A% + B%)
  FOR J% = 0 TO 9 STEP 9
   S0% = COS%(J%): S2% = COS%(J% + 2): S4% = COS%(J% + 4): S6% = COS%(J% + 6): S8% = COS%(J% + 8)
   T0% = S0% + SAR(S6%, 1): S0% = S0% - S6%
   T4% = (MULH(S4% + S2%, 0x7847d908) << 1): T2% = (MULH(S8% + S2%, 0x620dbe85) << 1)
   S6% = (MULH(S4% - S8%, 0x163a1a83) << 1): S4% = S4% + (S8% - S2%)
   S2% = S0% - SAR(S4%, 1): COS%(J% + 4) = S4% + S0%
   S8% = T0% - T2% + S6%: S0% = T0% - T4% + T2%: S4% = T0% + T4% - S6%
   S1% = COS%(J% + 1): S3% = COS%(J% + 3): S5% = COS%(J% + 5): S7% = COS%(J% + 7)
   S3% = (MULH(S3%, 0x6ed9eb99) << 1): T0% = (MULH(S5% + S1%, 0x7e0e2e2c) << 1)
   T4% = (MULH(S5% - S7%, 0x2bc750e2) << 1): T2% = (MULH(S1% + S7%, 0x5246dd4a) << 1)
   S1% = (MULH(S1% - S5% - S7%, 0x6ed9eb99) << 1)
   S5% = T0% - S3% - T2%: S7% = T4% - S3% - T0%: S3% = T4% + S3% - T2%
   COS%(J%) = S4% - S7%: COS%(J% + 1) = S2% + S1%: COS%(J% + 2) = S0% - S3%: COS%(J% + 3) = S8% + S5%
   COS%(J% + 5) = S8% - S5%: COS%(J% + 6) = S0% + S3%: COS%(J% + 7) = S2% - S1%: COS%(J% + 8) = S4% + S7%
  NEXT J%
  C% = COS%(0): S% = COS%(9): O% = OVL%(Y%)
  T% = (MULH(C%, 0x5679bd71) + MULH(S%, 0x5e5f1a98)) << 1
  OVL%(Y%) = (MULH(C%, 0x5e5f1a98) - MULH(S%, 0x5679bd71)) << 1
  GRA%(X%) = (MULH(O%, MDW%(Z%)) - MULH(T%, MDW%(Z% + 9))) << 1
  GRA%(X% + 17) = (MULH(O%, MDW%(Z% + 9)) + MULH(T%, MDW%(Z%))) << 1
  C% = COS%(1): S% = 0 - COS%(10): O% = OVL%(Y% + 1)
  T% = (MULH(C%, 0x4debe500) + MULH(S%, 0x658c9a2d)) << 1
  OVL%(Y% + 1) = (MULH(C%, 0x658c9a2d) - MULH(S%, 0x4debe500)) << 1
  GRA%(X% + 1) = (MULH(O%, MDW%(Z% + 1)) - MULH(T%, MDW%(Z% + 10))) << 1
  GRA%(X% + 16) = (MULH(O%, MDW%(Z% + 10)) + MULH(T%, MDW%(Z% + 1))) << 1
  C% = COS%(2): S% = COS%(11): O% = OVL%(Y% + 2)
  T% = (MULH(C%, 0x44c63bcf) + MULH(S%, 0x6bf44044)) << 1
  OVL%(Y% + 2) = (MULH(C%, 0x6bf44044) - MULH(S%, 0x44c63bcf)) << 1
  GRA%(X% + 2) = (MULH(O%, MDW%(Z% + 2)) - MULH(T%, MDW%(Z% + 11))) << 1
  GRA%(X% + 15) = (MULH(O%, MDW%(Z% + 11)) + MULH(T%, MDW%(Z% + 2))) << 1
  C% = COS%(3): S% = 0 - COS%(12): O% = OVL%(Y% + 3)
  T% = (MULH(C%, 0x3b1a9415) + MULH(S%, 0x71899225)) << 1
  OVL%(Y% + 3) = (MULH(C%, 0x71899225) - MULH(S%, 0x3b1a9415)) << 1
  GRA%(X% + 3) = (MULH(O%, MDW%(Z% + 3)) - MULH(T%, MDW%(Z% + 12))) << 1
  GRA%(X% + 14) = (MULH(O%, MDW%(Z% + 12)) + MULH(T%, MDW%(Z% + 3))) << 1
  C% = COS%(4): S% = COS%(13): O% = OVL%(Y% + 4)
  T% = (MULH(C%, 0x30fbc548) + MULH(S%, 0x7641af37)) << 1
  OVL%(Y% + 4) = (MULH(C%, 0x7641af37) - MULH(S%, 0x30fbc548)) << 1
  GRA%(X% + 4) = (MULH(O%, MDW%(Z% + 4)) - MULH(T%, MDW%(Z% + 13))) << 1
  GRA%(X% + 13) = (MULH(O%, MDW%(Z% + 13)) + MULH(T%, MDW%(Z% + 4))) << 1
  C% = COS%(5): S% = 0 - COS%(14): O% = OVL%(Y% + 5)
  T% = (MULH(C%, 0x267d8714) + MULH(S%, 0x7a1365a3)) << 1
  OVL%(Y% + 5) = (MULH(C%, 0x7a1365a3) - MULH(S%, 0x267d8714)) << 1
  GRA%(X% + 5) = (MULH(O%, MDW%(Z% + 5)) - MULH(T%, MDW%(Z% + 14))) << 1
  GRA%(X% + 12) = (MULH(O%, MDW%(Z% + 14)) + MULH(T%, MDW%(Z% + 5))) << 1
  C% = COS%(6): S% = COS%(15): O% = OVL%(Y% + 6)
  T% = (MULH(C%, 0x1bb44b0b) + MULH(S%, 0x7cf74485)) << 1
  OVL%(Y% + 6) = (MULH(C%, 0x7cf74485) - MULH(S%, 0x1bb44b0b)) << 1
  GRA%(X% + 6) = (MULH(O%, MDW%(Z% + 6)) - MULH(T%, MDW%(Z% + 15))) << 1
  GRA%(X% + 11) = (MULH(O%, MDW%(Z% + 15)) + MULH(T%, MDW%(Z% + 6))) << 1
  C% = COS%(7): S% = 0 - COS%(16): O% = OVL%(Y% + 7)
  T% = (MULH(C%, 0x10b5150b) + MULH(S%, 0x7ee7aa49)) << 1
  OVL%(Y% + 7) = (MULH(C%, 0x7ee7aa49) - MULH(S%, 0x10b5150b)) << 1
  GRA%(X% + 7) = (MULH(O%, MDW%(Z% + 7)) - MULH(T%, MDW%(Z% + 16))) << 1
  GRA%(X% + 10) = (MULH(O%, MDW%(Z% + 16)) + MULH(T%, MDW%(Z% + 7))) << 1
  C% = COS%(8): S% = COS%(17): O% = OVL%(Y% + 8)
  T% = (MULH(C%, 0x59551e1) + MULH(S%, 0x7fe0cfe4)) << 1
  OVL%(Y% + 8) = (MULH(C%, 0x7fe0cfe4) - MULH(S%, 0x59551e1)) << 1
  GRA%(X% + 8) = (MULH(O%, MDW%(Z% + 8)) - MULH(T%, MDW%(Z% + 17))) << 1
  GRA%(X% + 9) = (MULH(O%, MDW%(Z% + 17)) + MULH(T%, MDW%(Z% + 8))) << 1
  X% = X% + 18: Y% = Y% + 9
 NEXT I%
ENDPROC
REM The subbands BS% to BE% of short blocks: three transforms of 6 lines
DEF PROCSHORT
 X% = CH% * 576 + BS% * 18: Y% = CH% * 288 + BS% * 9
 FOR I% = BS% TO BE%
  FOR J% = 0 TO 2
   Z% = X% + J%: K% = J% * 6
   A% = 0 - GRA%(Z%): B% = GRA%(Z% + 6) + GRA%(Z% + 3): C% = GRA%(Z% + 12) + GRA%(Z% + 9)
   M% = (MULH(B%, 0x6ed9eb99) << 1): D% = A% - SAR(C%, 1)
   COS%(0) = D% + M%: COS%(1) = A% + C%: COS%(2) = D% - M%
   A% = GRA%(Z% + 15): B% = GRA%(Z% + 12) - GRA%(Z% + 9): C% = GRA%(Z% + 6) - GRA%(Z% + 3)
   M% = (MULH(B%, 0x6ed9eb99) << 1): D% = A% - SAR(C%, 1)
   COS%(3) = D% + M%: COS%(4) = 0 - (A% + C%): COS%(5) = D% - M%
   C% = COS%(0): S% = COS%(3): O% = OVL%(Y% + 6)
   T% = (MULH(C%, 0x4debe500) + MULH(S%, 0x658c9a2d)) << 1
   OVL%(Y% + 6) = (MULH(C%, 0x658c9a2d) - MULH(S%, 0x4debe500)) << 1
   TMP%(K%) = (MULH(O%, 0x7ee7aa49) - MULH(T%, 0x10b5150b)) << 1
   TMP%(K% + 5) = (MULH(O%, 0x10b5150b) + MULH(T%, 0x7ee7aa49)) << 1
   C% = COS%(1): S% = COS%(4): O% = OVL%(Y% + 7)
   T% = (MULH(C%, 0x30fbc548) + MULH(S%, 0x7641af37)) << 1
   OVL%(Y% + 7) = (MULH(C%, 0x7641af37) - MULH(S%, 0x30fbc548)) << 1
   TMP%(K% + 1) = (MULH(O%, 0x7641af37) - MULH(T%, 0x30fbc548)) << 1
   TMP%(K% + 4) = (MULH(O%, 0x30fbc548) + MULH(T%, 0x7641af37)) << 1
   C% = COS%(2): S% = COS%(5): O% = OVL%(Y% + 8)
   T% = (MULH(C%, 0x10b5150b) + MULH(S%, 0x7ee7aa49)) << 1
   OVL%(Y% + 8) = (MULH(C%, 0x7ee7aa49) - MULH(S%, 0x10b5150b)) << 1
   TMP%(K% + 2) = (MULH(O%, 0x658c9a2d) - MULH(T%, 0x4debe500)) << 1
   TMP%(K% + 3) = (MULH(O%, 0x4debe500) + MULH(T%, 0x658c9a2d)) << 1
  NEXT J%
  FOR J% = 0 TO 5
   GRA%(X% + J%) = OVL%(Y% + J%): OVL%(Y% + J%) = TMP%(J% + 12)
   GRA%(X% + J% + 6) = TMP%(J%): GRA%(X% + J% + 12) = TMP%(J% + 6)
  NEXT J%
  X% = X% + 18: Y% = Y% + 9
 NEXT I%
ENDPROC
REM Every second line of every second subband, with the sign inverted
DEF PROCSIGN
 Z% = CH% * 576 + 18
 FOR X% = Z% TO Z% + 540 STEP 36
  GRA%(X% + 1) = 0 - GRA%(X% + 1)
  GRA%(X% + 3) = 0 - GRA%(X% + 3)
  GRA%(X% + 5) = 0 - GRA%(X% + 5)
  GRA%(X% + 7) = 0 - GRA%(X% + 7)
  GRA%(X% + 9) = 0 - GRA%(X% + 9)
  GRA%(X% + 11) = 0 - GRA%(X% + 11)
  GRA%(X% + 13) = 0 - GRA%(X% + 13)
  GRA%(X% + 15) = 0 - GRA%(X% + 15)
  GRA%(X% + 17) = 0 - GRA%(X% + 17)
 NEXT X%
ENDPROC
REM ---- The synthesis ----
REM A DCT of 32 points for each of the 18 slots
DEF PROCDCT
 Z% = CH% * 576
 FOR X% = Z% TO Z% + 17
  X0% = GRA%(X%): X1% = GRA%(X% + 270): X2% = GRA%(X% + 288): X3% = GRA%(X% + 558)
  T0% = X0% + X3%: T1% = X1% + X2%: T2% = (MULH(X1% - X2%, 0x51852300) << 5): T3% = (MULH(X0% - X3%, 0x4013c280) << 1)
  TMP%(0) = T0% + T1%: TMP%(8) = (MULH(T0% - T1%, 0x404f467a) << 1): TMP%(16) = T3% + T2%: TMP%(24) = (MULH(T3% - T2%, 0x404f467a) << 1)
  X0% = GRA%(X% + 18): X1% = GRA%(X% + 252): X2% = GRA%(X% + 306): X3% = GRA%(X% + 540)
  T0% = X0% + X3%: T1% = X1% + X2%: T2% = (MULH(X1% - X2%, 0x6d0b2101) << 3): T3% = (MULH(X0% - X3%, 0x40b3457d) << 1)
  TMP%(1) = T0% + T1%: TMP%(9) = (MULH(T0% - T1%, 0x42e13c05) << 1): TMP%(17) = T3% + T2%: TMP%(25) = (MULH(T3% - T2%, 0x42e13c05) << 1)
  X0% = GRA%(X% + 36): X1% = GRA%(X% + 234): X2% = GRA%(X% + 324): X3% = GRA%(X% + 522)
  T0% = X0% + X3%: T1% = X1% + X2%: T2% = (MULH(X1% - X2%, 0x41d9577f) << 3): T3% = (MULH(X0% - X3%, 0x41fa2d83) << 1)
  TMP%(2) = T0% + T1%: TMP%(10) = (MULH(T0% - T1%, 0x48919f7a) << 1): TMP%(18) = T3% + T2%: TMP%(26) = (MULH(T3% - T2%, 0x48919f7a) << 1)
  X0% = GRA%(X% + 54): X1% = GRA%(X% + 216): X2% = GRA%(X% + 342): X3% = GRA%(X% + 504)
  T0% = X0% + X3%: T1% = X1% + X2%: T2% = (MULH(X1% - X2%, 0x5efc8d85) << 2): T3% = (MULH(X0% - X3%, 0x43f93409) << 1)
  TMP%(3) = T0% + T1%: TMP%(11) = (MULH(T0% - T1%, 0x52cb0e87) << 1): TMP%(19) = T3% + T2%: TMP%(27) = (MULH(T3% - T2%, 0x52cb0e87) << 1)
  X0% = GRA%(X% + 72): X1% = GRA%(X% + 198): X2% = GRA%(X% + 360): X3% = GRA%(X% + 486)
  T0% = X0% + X3%: T1% = X1% + X2%: T2% = (MULH(X1% - X2%, 0x4ad81a7e) << 2): T3% = (MULH(X0% - X3%, 0x46cc1bf8) << 1)
  TMP%(4) = T0% + T1%: TMP%(12) = (MULH(T0% - T1%, 0x64e23ffc) << 1): TMP%(20) = T3% + T2%: TMP%(28) = (MULH(T3% - T2%, 0x64e23ffc) << 1)
  X0% = GRA%(X% + 90): X1% = GRA%(X% + 180): X2% = GRA%(X% + 378): X3% = GRA%(X% + 468)
  T0% = X0% + X3%: T1% = X1% + X2%: T2% = (MULH(X1% - X2%, 0x7c7d1d78) << 1): T3% = (MULH(X0% - X3%, 0x4a9d9d09) << 1)
  TMP%(5) = T0% + T1%: TMP%(13) = (MULH(T0% - T1%, 0x43e22483) << 2): TMP%(21) = T3% + T2%: TMP%(29) = (MULH(T3% - T2%, 0x43e22483) << 2)
  X0% = GRA%(X% + 108): X1% = GRA%(X% + 162): X2% = GRA%(X% + 396): X3% = GRA%(X% + 450)
  T0% = X0% + X3%: T1% = X1% + X2%: T2% = (MULH(X1% - X2%, 0x6b6fcf05) << 1): T3% = (MULH(X0% - X3%, 0x4fae370b) << 1)
  TMP%(6) = T0% + T1%: TMP%(14) = (MULH(T0% - T1%, 0x6e3c9303) << 2): TMP%(22) = T3% + T2%: TMP%(30) = (MULH(T3% - T2%, 0x6e3c9303) << 2)
  X0% = GRA%(X% + 126): X1% = GRA%(X% + 144): X2% = GRA%(X% + 414): X3% = GRA%(X% + 432)
  T0% = X0% + X3%: T1% = X1% + X2%: T2% = (MULH(X1% - X2%, 0x5f4cf6ff) << 1): T3% = (MULH(X0% - X3%, 0x56601e79) << 1)
  TMP%(7) = T0% + T1%: TMP%(15) = (MULH(T0% - T1%, 0x519e4e01) << 4): TMP%(23) = T3% + T2%: TMP%(31) = (MULH(T3% - T2%, 0x519e4e01) << 4)
  FOR J% = 0 TO 24 STEP 8
   X0% = TMP%(J%): X1% = TMP%(J% + 1): X2% = TMP%(J% + 2): X3% = TMP%(J% + 3)
   X4% = TMP%(J% + 4): X5% = TMP%(J% + 5): X6% = TMP%(J% + 6): X7% = TMP%(J% + 7)
   XT% = X0% - X7%: X0% = X0% + X7%: X7% = X1% - X6%: X1% = X1% + X6%
   X6% = X2% - X5%: X2% = X2% + X5%: X5% = X3% - X4%: X3% = X3% + X4%
   X4% = X0% - X3%: X0% = X0% + X3%: X3% = X1% - X2%: X1% = X1% + X2%
   TMP%(J%) = X0% + X1%: TMP%(J% + 4) = (MULH(X0% - X1%, 0x5a827982) << 1)
   X5% = X5% + X6%: X6% = (MULH(X6% + X7%, 0x5a827982) << 1): X7% = X7% + XT%: X3% = (MULH(X3% + X4%, 0x5a827982) << 1)
   X5% = X5% - (MULH(X7%, 0x1975f5e0) << 1): X7% = X7% + (MULH(X5%, 0x30fbc54d) << 1): X5% = X5% - (MULH(X7%, 0x1975f5e0) << 1)
   X0% = XT% - X6%: XT% = XT% + X6%
   TMP%(J% + 1) = (MULH(XT% + X7%, 0x4140fb88) << 1)
   TMP%(J% + 2) = (MULH(X4% + X3%, 0x4545ea05) << 1)
   TMP%(J% + 3) = (MULH(X0% - X5%, 0x4cf8de79) << 1)
   TMP%(J% + 5) = (MULH(X0% + X5%, 0x73326b78) << 1)
   TMP%(J% + 6) = (MULH(X4% - X3%, 0x539eba80) << 2)
   TMP%(J% + 7) = (MULH(XT% - X7%, 0x5203677e) << 3)
  NEXT J%
  Y% = X%
  FOR J% = 0 TO 6
   T% = TMP%(J% + 24) + TMP%(J% + 25)
   GRA%(Y%) = TMP%(J%): GRA%(Y% + 18) = TMP%(J% + 16) + T%
   GRA%(Y% + 36) = TMP%(J% + 8) + TMP%(J% + 9): GRA%(Y% + 54) = TMP%(J% + 17) + T%
   Y% = Y% + 72
  NEXT J%
  GRA%(Y%) = TMP%(7): GRA%(Y% + 18) = TMP%(23) + TMP%(31): GRA%(Y% + 36) = TMP%(15): GRA%(Y% + 54) = TMP%(31)
 NEXT X%
ENDPROC
REM The window. Two slots go into two rows of 64 of SYN%, in the columns
REM 4 * I% + CH%, and 2 more for the second slot, and give 64 samples.
DEF PROCWINDOW
 X% = CH% * 576: Y% = 960 + CH%: P0% = CH% * 576
 FOR K% = 0 TO 8
  SYN%(Y% + 60) = GRA%(X% + 288): SYN%(Y% + 62) = GRA%(X%)
  SYN%(Y% + 124) = GRA%(X% + 289): SYN%(Y% + 126) = GRA%(X% + 1)
  A% = X% + 270
  FOR Z% = Y% + 56 TO Y% STEP -4
   B% = X% + X% + 576 - A%
   SYN%(Z%) = GRA%(B%): SYN%(Z% + 2) = GRA%(B% + 1)
   SYN%(Z% + 64) = GRA%(A% + 1): SYN%(Z% - 62) = GRA%(A%)
   A% = A% - 18
  NEXT Z%
  S% = P0%
  FOR Z% = Y% + 60 TO Y% + 124 STEP 64
   A% = MULH(SYN%(Z% - 64) - SYN%(Z% - 960), 0x74000) + MULH(SYN%(Z% - 896) + SYN%(Z% - 128), 0x354000) + MULH(SYN%(Z% - 192) - SYN%(Z% - 832), 0x72c000) + MULH(SYN%(Z% - 768) + SYN%(Z% - 256), 0x1fd4000)
   A% = A% + MULH(SYN%(Z% - 320) - SYN%(Z% - 704), 0x5084000) + MULH(SYN%(Z% - 640) + SYN%(Z% - 384), 0x66b8000) + MULH(SYN%(Z% - 448) - SYN%(Z% - 576), 0x249c4000) + MULH(SYN%(Z% - 512), 0x49478000)
   A% = SAR(A% + 136, 8)
   IF A% > 32767 THEN A% = 32767
   IF A% < -32768 THEN A% = -32768
   PCM%(S%) = A%
   A% = MULH(SYN%(Z% - 62), 1703936) + MULH(SYN%(Z% - 190), 25673728) + MULH(SYN%(Z% - 318), 159367168) + MULH(SYN%(Z% - 446), 1048887296)
   A% = A% + MULH(SYN%(Z% - 574), -163430400) + MULH(SYN%(Z% - 702), -737280) + MULH(SYN%(Z% - 830), 2392064) + MULH(SYN%(Z% - 958), -81920)
   A% = SAR(A% + 136, 8)
   IF A% > 32767 THEN A% = 32767
   IF A% < -32768 THEN A% = -32768
   PCM%(S% + 16) = A%
   S% = S% + 32
  NEXT Z%
  FOR J% = 0 TO 1
   Q% = 0: N% = 0
   FOR Z% = Y% + J% + J% + 56 TO Y% + J% + J% STEP -4
    V% = SYN%(Z%): U% = SYN%(Z% - 960)
    B% = MULH(V%, WIN%(Q% + 1))
    A% = MULH(V%, WIN%(Q%))
    B% = B% + MULH(U%, WIN%(Q%))
    A% = A% - MULH(U%, WIN%(Q% + 1))
    V% = SYN%(Z% - 64): U% = SYN%(Z% - 896)
    B% = B% + MULH(V%, WIN%(Q% + 3))
    A% = A% - MULH(V%, WIN%(Q% + 2))
    B% = B% + MULH(U%, WIN%(Q% + 2))
    A% = A% + MULH(U%, WIN%(Q% + 3))
    V% = SYN%(Z% - 128): U% = SYN%(Z% - 832)
    B% = B% + MULH(V%, WIN%(Q% + 5))
    A% = A% + MULH(V%, WIN%(Q% + 4))
    B% = B% + MULH(U%, WIN%(Q% + 4))
    A% = A% - MULH(U%, WIN%(Q% + 5))
    V% = SYN%(Z% - 192): U% = SYN%(Z% - 768)
    B% = B% + MULH(V%, WIN%(Q% + 7))
    A% = A% - MULH(V%, WIN%(Q% + 6))
    B% = B% + MULH(U%, WIN%(Q% + 6))
    A% = A% + MULH(U%, WIN%(Q% + 7))
    V% = SYN%(Z% - 256): U% = SYN%(Z% - 704)
    B% = B% + MULH(V%, WIN%(Q% + 9))
    A% = A% + MULH(V%, WIN%(Q% + 8))
    B% = B% + MULH(U%, WIN%(Q% + 8))
    A% = A% - MULH(U%, WIN%(Q% + 9))
    V% = SYN%(Z% - 320): U% = SYN%(Z% - 640)
    B% = B% + MULH(V%, WIN%(Q% + 11))
    A% = A% - MULH(V%, WIN%(Q% + 10))
    B% = B% + MULH(U%, WIN%(Q% + 10))
    A% = A% + MULH(U%, WIN%(Q% + 11))
    V% = SYN%(Z% - 384): U% = SYN%(Z% - 576)
    B% = B% + MULH(V%, WIN%(Q% + 13))
    A% = A% + MULH(V%, WIN%(Q% + 12))
    B% = B% + MULH(U%, WIN%(Q% + 12))
    A% = A% - MULH(U%, WIN%(Q% + 13))
    V% = SYN%(Z% - 448): U% = SYN%(Z% - 512)
    B% = B% + MULH(V%, WIN%(Q% + 15))
    A% = A% - MULH(V%, WIN%(Q% + 14))
    B% = B% + MULH(U%, WIN%(Q% + 14))
    A% = A% + MULH(U%, WIN%(Q% + 15))
    Q% = Q% + 16: N% = N% + 1: S% = P0% + (J% << 5)
    A% = SAR(A% + 136, 8)
    IF A% > 32767 THEN A% = 32767
    IF A% < -32768 THEN A% = -32768
    PCM%(S% + N%) = A%
    B% = SAR(B% + 136, 8)
    IF B% > 32767 THEN B% = 32767
    IF B% < -32768 THEN B% = -32768
    PCM%(S% + 32 - N%) = B%
   NEXT Z%
  NEXT J%
  X% = X% + 2: Y% = Y% + 128: P0% = P0% + 64
 NEXT K%
ENDPROC
REM The last 15 rows go to the start
DEF PROCROWS
 FOR I% = 0 TO 952 STEP 8
  SYN%(I%) = SYN%(I% + 1152): SYN%(I% + 1) = SYN%(I% + 1153)
  SYN%(I% + 2) = SYN%(I% + 1154): SYN%(I% + 3) = SYN%(I% + 1155)
  SYN%(I% + 4) = SYN%(I% + 1156): SYN%(I% + 5) = SYN%(I% + 1157)
  SYN%(I% + 6) = SYN%(I% + 1158): SYN%(I% + 7) = SYN%(I% + 1159)
 NEXT I%
ENDPROC
REM The samples to the player, whose FIFO holds a POKE up while it is full
DEF PROCOUT
 IF NC% = 2 THEN
  FOR I% = 0 TO 575
   POKE 0xFFFFFF0A, (PCM%(I%) << 16) OR (PCM%(I% + 576) AND 0xFFFF)
  NEXT I%
 ELSE
  FOR I% = 0 TO 575
   POKE 0xFFFFFF0A, (PCM%(I%) << 16) OR (PCM%(I%) AND 0xFFFF)
  NEXT I%
 ENDIF
ENDPROC
