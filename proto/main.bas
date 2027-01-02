REM main.bas: plays one file with the procedures of src/basic/mp3dec.bas,
REM for bascomp.py. GN% is the volume.
DIM BUF%(8195), MAI%(5000), GRA%(1160), OVL%(575), SYN%(2111), PCM%(1151)
DIM TMP%(575), CX%(17), ISC%(42), IST%(77)
DIM GPL%(3), GBV%(3), GGG%(3), GSC%(3), GBT%(3), GMX%(3), GNL%(3), GNS%(3)
DIM GPF%(3), GSS%(3), GCT%(3), GSI%(3), GSB%(3), GTS%(11), GRC%(11), GSG%(11)
DIM BMM%(39), BSH%(39), BHB%(39), BUP%(39), MXB%(2), SIZ%(3)
GN% = 65536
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
 IF EQ% = 0 THEN PROCMAIN ELSE SY% = 0: OK% = 0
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
   PROCKEEP
   PROCOUT
  NEXT GR%
  REM The player starts with two frames in its FIFO, or at the end
  PF% = PF% + 1
  IF PF% = 2 THEN POKE 0xFFFFFF0B, HZ%
 ENDIF
 IF EQ% = 0 THEN PROCSAVE
 NF% = NF% + 1
 BP% = BP% + FS%
LOOP
REM The samples that the player still has, and UN%, whether it ran dry
UN% = PEEK(0xFFFFFF0C) AND 0x8000
IF PF% < 2 THEN POKE 0xFFFFFF0B, HZ%
DO WHILE (PEEK(0xFFFFFF0C) AND 0x1FFF) > 0
LOOP
END
