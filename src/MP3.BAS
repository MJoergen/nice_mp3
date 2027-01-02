10 REM nice_mp3: the browser, the tags, and the panel (README.md)
20 REM MP3CORE.BIN plays; this program does the rest
24 REM the core at 0x4E000 needs NiceMonMEGA65 V4.0, whose programs start
25 REM at 0x40000, below HIMEM, and the sample player, whose depth in
26 REM PCM_STATUS is not 0, a MEGA65: the Nexys4DDR's reads 0
27 IF HIMEM < 0x40000 THEN PRINT "nice_mp3 needs NiceMonMEGA65 V4.0 or later": END
28 IF PEEK(0xFFFFFF0C) = 0 THEN PRINT "No sample player: nice_mp3 needs a MEGA65": END
30 HIMEM = 0x4E000: TRAP 9000: FE = 0: EM$ = ""
40 LOAD "MP3CORE.BIN"
50 IF FE THEN PRINT "MP3CORE.BIN: "; EM$: END
60 C = 0x4E000: CP = C + 16: VN$ = "V2.0"
70 R = USR(C): IF R < 0 THEN PRINT "No sample player: nice_mp3 needs a MEGA65": END
75 IF R < 3 THEN PRINT "MP3CORE.BIN is older than MP3.BAS": END
80 PROCSETUP: PROCCFG: PROCFIRST: PROCDRAW: PROCCUR
90 REM the main loop: the sound first, then a key, then the work that waits
100 DO
110   IF PS = 1 AND PE = 0 THEN PROCPUMP
120   IF PE THEN PROCENDED
130   IF T <> TS THEN PROCTIME
140   K = FNKEY
150   IF K THEN PROCKEY(K) ELSE IF KP AND TI - KT > 300000 THEN PROCCURINFO
160 LOOP UNTIL QT
170 PROCQUIT
180 END
190 REM the arrays, and the variables as each start sets them
200 DEF PROCSETUP
210   LOCAL I
220   DIM L$(500), LZ(500), IX%(500), PL%(500), PO%(500), BR(1, 14), RT(2)
230   FOR I = 1 TO 14: READ BR(0, I): NEXT: FOR I = 1 TO 14: READ BR(1, I): NEXT
240   FOR I = 0 TO 2: READ RT(I): NEXT
250   H1$ = "": H2$ = "": FB$ = ""
260   FOR I = 1 TO 78: H1$ = H1$ + CHR$(0x80): H2$ = H2$ + CHR$(0x84): NEXT
270   FOR I = 1 TO 54: FB$ = FB$ + CHR$(0x88): NEXT
280   LR = 2: LN = 22: PR = 25: VO = 15: TS = -1: X = RND(0)
282   PS = 0: PE = 0: LP = 0: T = 0: KP = 0: KT = 0: QT = 0: TM = 0: RP = 0: SH = 0
284   PN = 0: PQ = 0: TK = 0: NL = 0: NI = 0: NF = 0: LC = 0: LT = 0: TA = 0: TT = 0
286   GL = -1: GX = 0: GK = 0: QL = -1: QX = 0: QE = 0: QK = 0: CF$ = "": PF$ = ""
288   GT$ = "": GA$ = "": GF$ = "": GLT$ = "": QT$ = "": QA$ = "": QF$ = "": QLT$ = ""
289   AR$ = "": AL$ = "": YR$ = "": A$ = "": GN$ = ""
290   REM the user's colors, the monitor's word at 0xFFFFF002, for the end
300   OC = PEEK(0xFFFFF002): CURSOR OFF
310 ENDPROC
320 REM the bit rates of Layer III, MPEG-1 and MPEG-2, and the rates of MPEG-1
330 DATA 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320
340 DATA 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160
350 DATA 44100, 48000, 32000
360 REM
400 REM MP3.CFG: the folder, the volume, repeat, shuffle, and TEST for the tests
410 DEF PROCCFG
420   LOCAL A$
430   CF$ = "MUSIC": FE = 0: DOPEN#1, "MP3.CFG"
440   IF FE = 0 THEN
450     IF NOT EOF(1) THEN LINE INPUT#1, CF$
460     IF NOT EOF(1) THEN LINE INPUT#1, A$: VO = VAL(A$)
470     IF NOT EOF(1) THEN LINE INPUT#1, A$: RP = VAL(A$)
480     IF NOT EOF(1) THEN LINE INPUT#1, A$: SH = VAL(A$)
490     IF NOT EOF(1) THEN LINE INPUT#1, A$: TM = (A$ = "TEST")
500     DCLOSE#1
510   ENDIF
520   IF VO < 0 OR VO > 15 THEN VO = 15
530   IF RP < 0 OR RP > 2 THEN RP = 0
540   SH = SH <> 0: FE = 0: EM$ = "": X = USR(C + 5, VO)
550 ENDPROC
560 DEF PROCSAVECFG
570   FE = 0: DOPEN#1, "MP3.CFG", W
580   IF FE = 0 THEN PRINT#1, CF$: PRINT#1, VO: PRINT#1, RP: PRINT#1, -SH: IF TM THEN PRINT#1, "TEST"
590   DCLOSE#1
600 ENDPROC
610 REM the folder of MP3.CFG, or else MUSIC, or else NICE itself
620 DEF PROCFIRST
630   PROCREAD
640   IF FE AND CF$ <> "MUSIC" THEN CF$ = "MUSIC": FE = 0: PROCREAD
650   IF FE THEN CF$ = "": FE = 0: PROCREAD
660   PROCSEL(""): IF LM >= 0 THEN EM$ = ""
670 ENDPROC
680 REM
1000 REM a key: the codes of FNKEY
1010 DEF PROCKEY(K)
1020   IF EM$ <> "" THEN EM$ = "": PROCPANEL
1030   IF K = 1001 THEN PROCMOVE(LC - 1)
1040   IF K = 1002 THEN PROCMOVE(LC + 1)
1050   IF K = 1006 THEN PROCMOVE(LC - LN)
1060   IF K = 1007 THEN PROCMOVE(LC + LN)
1070   IF K = 1005 THEN PROCMOVE(0)
1080   IF K = 13 THEN PROCENTER
1090   IF K = 127 THEN PROCBACK
1100   IF K = 32 THEN PROCPAUSE
1110   IF K = 115 AND PS THEN PROCSTOP
1120   IF K = 1004 THEN PROCSEEK(-10)
1130   IF K = 1003 THEN PROCSEEK(10)
1140   IF K = 60 THEN PROCSEEK(-60)
1150   IF K = 62 THEN PROCSEEK(60)
1160   IF K = 110 AND PS THEN PROCSKIP(1)
1170   IF K = 112 AND PS THEN PROCPREV
1180   IF K = 43 OR K = 61 THEN PROCVOLUME(1)
1190   IF K = 45 THEN PROCVOLUME(-1)
1200   IF K = 114 THEN RP = (RP + 1) MOD 3: PROCPANEL
1210   IF K = 122 THEN PROCSHUFFLE
1220   IF K = 104 THEN PROCHELP
1230   IF K = 113 THEN QT = 1
1240   IF K >= 65 AND K <= 90 OR K >= 48 AND K <= 57 THEN PROCJUMP(K)
1260 ENDPROC
1270 REM the next key: a byte, or 1001 to 1004 for the cursor keys up, down,
1280 REM right, and left, 1005 HOME, 1006 Page Up, and 1007 Page Down. The
1290 REM other control codes are 0. In MP3.CFG's TEST mode CTRL-X halts the core
1300 DEF FNKEY
1310   LOCAL K, J
1320   GET K: IF K = 0 THEN = 0
1330   IF K = 24 AND TM THEN CURSOR 30, 0: HALT
1340   IF K <> 27 THEN IF K = 13 OR K >= 32 THEN = K ELSE = 0
1350   GET J: IF J = 79 THEN GET K: = 0
1360   IF J <> 91 THEN = 0
1370   GET K: IF K >= 65 AND K <= 68 THEN = 1000 + K - 64
1380   IF K = 72 THEN = 1005
1390   J = 0: DO WHILE K >= 48 AND K <= 57: J = J * 10 + K - 48: GET K: LOOP
1400   IF J = 5 THEN = 1006
1410   IF J = 6 THEN = 1007
1420 = 0
1430 REM
1500 REM the cursor of the list to row N, and the panel after it
1510 DEF PROCMOVE(N)
1520   LOCAL O
1530   IF N > NI - 1 THEN N = NI - 1
1540   IF N < 0 THEN N = 0
1550   IF N = LC THEN ENDPROC
1560   O = LC: LC = N
1570   IF LC < LT OR LC >= LT + LN THEN
1580     IF LC < LT THEN LT = LC ELSE LT = LC - LN + 1
1590     PROCROWS
1600   ELSE
1610     PROCROW(O - LT): PROCROW(LC - LT)
1620   ENDIF
1630   PROCCUR
1640 ENDPROC
1650 REM the next name that starts with the character K
1660 DEF PROCJUMP(K)
1670   LOCAL I, J, N
1680   IF NI = 0 THEN ENDPROC
1690   DO
1700     J = J + 1: I = (LC + J) MOD NI: N = ASC(L$(IX%(I)))
1710     IF N >= 97 AND N <= 122 THEN N = N - 32
1720   LOOP UNTIL N = K OR J >= NI
1730   IF N = K THEN PROCMOVE(I)
1740 ENDPROC
1750 REM the panel for the row of the cursor: a folder at once, a file's tag
1760 REM once the cursor has stayed on it for 0.3 s, when nothing plays
1770 DEF PROCCUR
1780   LOCAL N$
1790   IF PS OR NI = 0 THEN ENDPROC
1800   N$ = L$(IX%(LC)): QT$ = N$: QA$ = "": QF$ = "": QLT$ = "": KP = 0
1810   IF RIGHT$(N$, 1) = "/" THEN QT$ = LEFT$(N$, LEN(N$) - 1)
1820   IF RIGHT$(N$, 1) <> "/" THEN KP = 1: KT = TI
1830   PROCPANEL
1840 ENDPROC
1850 DEF PROCCURINFO
1860   KP = 0
1870   IF PS = 0 THEN PROCINFO(FNJOIN$(CF$, L$(IX%(LC))), L$(IX%(LC))): PROCPANEL
1880 ENDPROC
1890 REM
2000 REM RETURN: a folder opened, or the file played, with those after it
2010 DEF PROCENTER
2020   LOCAL N$
2030   IF NI = 0 THEN ENDPROC
2040   N$ = L$(IX%(LC))
2050   IF N$ = "../" THEN PROCBACK: ENDPROC
2060   IF RIGHT$(N$, 1) = "/" THEN CF$ = FNJOIN$(CF$, LEFT$(N$, LEN(N$) - 1)): PROCOPENDIR(""): ENDPROC
2070   IF FNKIND(N$) THEN PROCPLAYHERE
2080 ENDPROC
2090 REM DEL: the folder above, with the cursor on the one left
2100 DEF PROCBACK
2110   LOCAL J, X, S$
2120   IF CF$ = "" THEN ENDPROC
2130   DO
2140     X = INSTR(CF$, "/", J + 1): IF X THEN J = X
2150   LOOP UNTIL X = 0
2160   S$ = MID$(CF$, J + 1) + "/"
2170   IF J THEN CF$ = LEFT$(CF$, J - 1) ELSE CF$ = ""
2180   PROCOPENDIR(S$)
2190 ENDPROC
2200 DEF PROCOPENDIR(S$)
2210   PROCREAD: PROCSEL(S$): PROCTITLE: PROCROWS: PROCCUR
2220 ENDPROC
2230 REM the names of the folder CF$ into L$, and their order into IX%: the
2240 REM folders, then the files, each sorted. FE when the folder fails
2250 DEF PROCREAD
2260   LOCAL N$, I
2265   LM = 0: FOR I = 0 TO 500: L$(I) = "": NEXT: LM = FRE(0) - 5000
2270   NL = 0: NI = 0: NF = 0: IF CF$ <> "" THEN L$(0) = "../": LZ(0) = 0: NL = 1
2275   FE = 0: N$ = ""
2280   IF LEN(CF$) > 80 THEN FE = 23: EM$ = "BASIC lists paths of 80 characters" ELSE N$ = DIR$(CF$)
2290   DO WHILE N$ <> "" AND FE = 0
2300     IF ASC(N$) <> 46 THEN IF NL > 500 OR LM < LEN(N$) + 2 THEN LM = -1 ELSE L$(NL) = N$: LZ(NL) = LOF(0): NL = NL + 1: LM = LM - LEN(N$) - 2
2310     IF PS = 1 AND TI - LP > 20000 THEN PROCPUMP
2320     N$ = DIR$
2330   LOOP
2335   IF LM < 0 AND FE = 0 THEN EM$ = "Only the first " + STR$(NL) + " names: no memory for more"
2340   IF NL = 0 THEN ENDPROC
2350   FOR I = 0 TO NL - 1: IF RIGHT$(L$(I), 1) = "/" THEN IX%(NI) = I: NI = NI + 1
2360   NEXT: NF = NI
2370   FOR I = 0 TO NL - 1: IF RIGHT$(L$(I), 1) <> "/" THEN IX%(NI) = I: NI = NI + 1
2380   NEXT
2390   PROCSORT(-(CF$ <> ""), NF): PROCSORT(NF, NI)
2400 ENDPROC
2410 REM a shell sort of IX%(A) to IX%(B - 1) by their names
2420 DEF PROCSORT(A, B)
2430   LOCAL G, I, J, V
2440   G = INT((B - A) / 2)
2450   DO WHILE G > 0
2460     FOR I = A + G TO B - 1
2470       V = IX%(I): J = I
2480       DO WHILE J >= A + G
2490         IF L$(IX%(J - G)) <= L$(V) THEN EXIT
2500         IX%(J) = IX%(J - G): J = J - G
2510       LOOP
2520       IX%(J) = V
2530       IF PS = 1 AND TI - LP > 20000 THEN PROCPUMP
2540     NEXT
2550     G = INT(G / 2)
2560   LOOP
2570 ENDPROC
2580 REM the cursor on the name S$, or on the first row
2590 DEF PROCSEL(S$)
2600   LOCAL I
2610   LC = 0: LT = 0
2620   IF S$ = "" OR NI = 0 THEN ENDPROC
2630   FOR I = 0 TO NI - 1: IF L$(IX%(I)) = S$ THEN LC = I
2640   NEXT
2650   IF LC >= LN THEN LT = LC - LN DIV 2
2660   IF LT > NI - LN THEN LT = NI - LN
2670   IF LT < 0 THEN LT = 0
2680 ENDPROC
2690 REM
3000 REM the screen: the title, the list, the panel, and the keys
3010 DEF PROCDRAW
3020   BACKGROUND 0: FOREGROUND 15: CLS: CURSOR OFF
3030   PROCTITLE: PROCROWS
3040   FOREGROUND 6: CURSOR 1, 24: PRINT H2$;: CURSOR 1, 29: PRINT H2$;
3050   FOREGROUND 12: CURSOR 0, 30
3060   PRINT " "; CHR$(0x91); CHR$(0x93); " choose  RETURN play/open  DEL back  SPACE pause  ";
3070   PRINT CHR$(0x90); CHR$(0x92); " < > seek  n p next/prev";
3080   CURSOR 0, 31: PRINT " + - volume  s stop  r repeat  z shuffle  h help  q quit";
3090   PROCPANEL
3100 ENDPROC
3110 DEF PROCTITLE
3120   LOCAL F$
3130   F$ = "NICE": IF CF$ <> "" THEN F$ = "NICE/" + CF$
3140   IF LEN(F$) > 60 THEN F$ = "..." + RIGHT$(F$, 57)
3150   CURSOR 0, 0: BACKGROUND 0: FOREGROUND 7
3160   PRINT " nice_mp3 "; VN$; SPC(69 - LEN(VN$) - LEN(F$)); F$;
3170   CURSOR 1, 1: FOREGROUND 6: PRINT H1$;
3180 ENDPROC
3190 DEF PROCROWS
3200   LOCAL R
3210   FOR R = 0 TO LN - 1: PROCROW(R): IF PS = 1 AND TI - LP > 20000 THEN PROCPUMP
3215   NEXT
3220 ENDPROC
3230 REM row R of the list: the mark, the name, and the size
3240 DEF PROCROW(R)
3250   LOCAL I, N$, S$, M$
3260   I = LT + R: CURSOR 0, LR + R: BACKGROUND 0
3270   IF I >= NI THEN PRINT SPC(79);: ENDPROC
3280   N$ = L$(IX%(I)): M$ = " ": FOREGROUND 15
3290   IF RIGHT$(N$, 1) = "/" THEN S$ = "<DIR>": FOREGROUND 14 ELSE S$ = FNSIZE$(LZ(IX%(I))): IF FNKIND(N$) = 0 THEN FOREGROUND 11
3300   IF N$ = "../" THEN N$ = ".."
3310   IF PS THEN IF CF$ = PF$ AND N$ = GN$ THEN M$ = "*"
3320   IF I = LC THEN BACKGROUND 6: IF M$ = " " THEN M$ = ">"
3330   IF LEN(N$) > 66 THEN N$ = LEFT$(N$, 63) + "..."
3340   PRINT " "; M$; " "; N$; SPC(66 - LEN(N$)); SPC(10 - LEN(S$)); S$;
3350   BACKGROUND 0
3360 ENDPROC
3370 REM the panel: the track that plays, or the file under the cursor
3380 DEF PROCPANEL
3390   LOCAL S$, M$, A$, X
3400   CURSOR 0, PR: BACKGROUND 0
3410   IF EM$ <> "" THEN
3420     FOREGROUND 2: A$ = LEFT$(EM$, 77): PRINT " "; A$; SPC(78 - LEN(A$));
3430   ELSE
3440     S$ = "": IF PS = 1 THEN S$ = "PLAYING"
3450     IF PS = 2 THEN S$ = "PAUSED"
3460     M$ = "": IF RP = 1 THEN M$ = "repeat folder"
3470     IF RP = 2 THEN M$ = "repeat track"
3480     IF SH THEN IF M$ = "" THEN M$ = "shuffle" ELSE M$ = M$ + "  shuffle"
3490     A$ = QT$: IF PS THEN A$ = GT$
3500     X = 67 - LEN(M$): IF LEN(A$) > X THEN A$ = LEFT$(A$, X - 3) + "..."
3510     FOREGROUND 5: PRINT " "; S$; SPC(9 - LEN(S$));
3520     FOREGROUND 15: PRINT A$; SPC(68 - LEN(A$) - LEN(M$));: FOREGROUND 12: PRINT M$;
3530   ENDIF
3540   A$ = QA$: IF PS THEN A$ = GA$
3550   A$ = LEFT$(A$, 68): CURSOR 0, PR + 1: FOREGROUND 15: PRINT SPC(10); A$; SPC(68 - LEN(A$));
3560   PROCTIME
3570   A$ = QF$: IF PS THEN A$ = GF$
3580   A$ = LEFT$(A$, 52): CURSOR 0, PR + 3: FOREGROUND 12: PRINT SPC(10); A$; SPC(53 - LEN(A$));
3590   PROCVOL
3600 ENDPROC
3610 REM the bar of the time played, and the time and the length
3620 DEF PROCTIME
3630   LOCAL X, S$
3640   TS = T: CURSOR 10, PR + 2: BACKGROUND 0: FOREGROUND 13
3650   IF PS AND GL > 0 THEN X = INT(T * 100 / GL): IF X > 100 THEN X = 100
3660   PRINT LEFT$(FB$, X DIV 2);: IF X MOD 2 THEN PRINT CHR$(0x8C);
3670   PRINT SPC(50 - (X + 1) DIV 2);
3680   IF PS THEN S$ = FNT$(T) + " / " + GLT$ ELSE S$ = QLT$
3690   FOREGROUND 15: PRINT SPC(19 - LEN(S$)); S$;
3700 ENDPROC
3710 DEF PROCVOL
3720   CURSOR 63, PR + 3: BACKGROUND 0: FOREGROUND 12: PRINT "volume ";
3730   FOREGROUND 13: PRINT LEFT$(FB$, VO DIV 2);: IF VO MOD 2 THEN PRINT CHR$(0x8C);
3740   PRINT SPC(8 - (VO + 1) DIV 2);
3750 ENDPROC
3760 REM h: the keys over the list, until a key
3770 DEF PROCHELP
3780   LOCAL I, A$, K
3790   RESTORE 3870
3800   FOR I = 0 TO LN - 1: READ A$: CURSOR 0, LR + I: BACKGROUND 0: FOREGROUND 15: PRINT " "; A$; SPC(78 - LEN(A$));: NEXT
3810   DO
3820     IF PS = 1 AND PE = 0 THEN PROCPUMP
3830     IF T <> TS THEN PROCTIME
3840     K = FNKEY
3850   LOOP UNTIL K OR PE
3860   PROCROWS
3865 ENDPROC
3870 DATA "The keys", ""
3880 DATA "  up, down          a row; CTRL and MEGA with them a page"
3890 DATA "  CLR/HOME          the first row"
3900 DATA "  A to Z, 0 to 9    the next name that starts with it, with SHIFT"
3910 DATA "  RETURN            open the folder, or play the file and those after it"
3920 DATA "  DEL               the folder above"
3930 DATA "  SPACE             pause, and play on"
3940 DATA "  s                 stop"
3950 DATA "  left, right       10 seconds back or on; < and > 60 seconds"
3960 DATA "  n, p              the next or the previous track"
3970 DATA "  +, -              the volume"
3980 DATA "  r                 repeat: off, the folder, or the track"
3990 DATA "  z                 shuffle, on or off"
4000 DATA "  q                 back to BASIC, with the folder and the settings kept"
4005 DATA "", "  > marks the cursor, and * the track that plays"
4010 DATA "", "Any key goes back to the list.", "", "", ""
4020 REM
4100 REM playing: the files of the folder that can play, from row LC. PL% has
4102 REM their places in L$, as names take much memory, and FNTRACK$ the name
4110 DEF PROCPLAYHERE
4120   LOCAL I, J, K, N$
4130   PN = 0
4140   FOR I = NF TO NI - 1
4150     N$ = L$(IX%(I)): K = FNKIND(N$): IF K AND I = LC THEN J = PN
4160     IF K THEN PL%(PN) = IX%(I): PO%(PN) = PN: PN = PN + 1
4170   NEXT
4180   PF$ = CF$
4190   IF SH THEN PROCSHUF(J): PQ = 0 ELSE PQ = J
4200   PROCSTART
4210 ENDPROC
4220 REM the order of PL% shuffled, with the track J first
4230 DEF PROCSHUF(J)
4240   LOCAL I, K, X
4250   FOR I = PN - 1 TO 1 STEP -1: K = INT(RND(1) * (I + 1)): X = PO%(I): PO%(I) = PO%(K): PO%(K) = X: NEXT
4260   FOR I = 0 TO PN - 1: IF PO%(I) = J THEN K = I
4270   NEXT: PO%(K) = PO%(0): PO%(0) = J
4280 ENDPROC
4290 REM the track at PQ of the order: its tag, then the core's Open
4300 DEF PROCSTART
4310   LOCAL I, R, P$
4320   R = USR(C + 6): PS = 0: PE = 0
4330   TK = PO%(PQ): GN$ = FNTRACK$(PL%(TK)): P$ = FNJOIN$(PF$, GN$)
4340   PROCINFO(P$, GN$)
4350   GT$ = QT$: GA$ = QA$: GF$ = QF$: GL = QL: GX = QX: GLT$ = QLT$: GK = QK
4360   FOR I = 1 TO LEN(P$): POKE CP + I - 1, ASC(MID$(P$, I, 1)): NEXT: POKE CP + LEN(P$), 0
4370   R = USR(C + 1, CP)
4380   IF R < 0 THEN EM$ = FNERR$(R) ELSE PS = 1: T = 0: TS = -1: LP = TI
4390   PROCROWS: PROCPANEL
4400 ENDPROC
4401 REM the name at the place J of the folder PF$: in L$, or else, when the
4402 REM list shows another folder, found as PROCREAD finds it. The DCLOSE
4403 REM gives the listing's handle back
4404 DEF FNTRACK$(J)
4405   LOCAL N$, I
4406   IF PF$ = CF$ THEN = L$(J)
4407   I = -(PF$ <> ""): FE = 0: N$ = DIR$(PF$)
4408   DO WHILE N$ <> "" AND FE = 0
4409     IF ASC(N$) <> 46 THEN IF I = J THEN EXIT ELSE I = I + 1
4410     N$ = DIR$
4411   LOOP
4412   DCLOSE
4413 = N$
4414 DEF PROCSTOP
4420   LOCAL R
4430   R = USR(C + 6): PS = 0: PE = 0: TS = T
4440   PROCROWS: PROCCUR
4450 ENDPROC
4460 REM the sound: the core's Play, whose end the main loop takes
4470 DEF PROCPUMP
4480   LOCAL R
4490   R = USR(C + 2): LP = TI
4500   IF R < 0 THEN PE = R ELSE T = R
4510 ENDPROC
4520 REM the end of a track, or an error of Play
4530 DEF PROCENDED
4540   LOCAL R, U
4550   R = PE: PE = 0
4560   IF R < -1 THEN EM$ = FNERR$(R): PROCSTOP: ENDPROC
4570   U = USR(C + 7)
4580   IF U = 1 THEN EM$ = "Too slow: 1 underrun"
4590   IF U > 1 THEN EM$ = "Too slow: " + STR$(U) + " underruns"
4600   IF RP = 2 THEN PROCSTART ELSE PROCSKIP(1)
4610 ENDPROC
4620 REM n and p, and the end of a track: D tracks on in the order
4630 DEF PROCSKIP(D)
4640   PQ = PQ + D
4650   IF PQ >= PN THEN IF RP = 1 THEN PQ = 0 ELSE PQ = PN - 1: PROCSTOP: ENDPROC
4660   IF PQ < 0 THEN IF RP = 1 THEN PQ = PN - 1 ELSE PQ = 0
4670   PROCSTART
4680 ENDPROC
4690 DEF PROCPREV
4700   LOCAL R
4710   IF T < 3 THEN PROCSKIP(-1): ENDPROC
4720   R = USR(C + 4, 0, GX): T = 0
4730 ENDPROC
4740 DEF PROCPAUSE
4750   LOCAL R
4760   IF PS = 0 THEN ENDPROC
4770   IF PS = 1 THEN R = USR(C + 3, 1): PS = 2 ELSE R = USR(C + 3, 0): PS = 1: LP = TI
4780   PROCPANEL
4790 ENDPROC
4800 DEF PROCSEEK(D)
4810   LOCAL S, R
4820   IF PS = 0 THEN ENDPROC
4830   S = T + D: IF S < 0 THEN S = 0
4840   IF GL > 0 AND S >= GL THEN PROCSKIP(1): ENDPROC
4850   R = USR(C + 4, S, GX)
4860   IF R < 0 THEN EM$ = FNERR$(R): PROCPANEL ELSE T = S
4870 ENDPROC
4880 DEF PROCVOLUME(D)
4890   LOCAL R
4900   VO = VO + D: IF VO < 0 THEN VO = 0
4910   IF VO > 15 THEN VO = 15
4920   R = USR(C + 5, VO): PROCVOL
4930 ENDPROC
4940 REM z: a new order, from the track that plays, or the folder's again
4950 DEF PROCSHUFFLE
4960   LOCAL I
4970   SH = NOT SH
4980   IF PS AND SH THEN PROCSHUF(TK): PQ = 0
4990   IF PS AND NOT SH THEN FOR I = 0 TO PN - 1: PO%(I) = I: NEXT: PQ = TK
5000   PROCPANEL
5010 ENDPROC
5020 DEF PROCQUIT
5030   LOCAL R
5040   R = USR(C + 6): PROCSAVECFG
5050   FOREGROUND (OC >> 16) AND 15, (OC >> 12) AND 15, (OC >> 8) AND 15
5060   BACKGROUND (OC >> 28) AND 15, (OC >> 24) AND 15, (OC >> 20) AND 15
5070   CLS: CURSOR ON
5080 ENDPROC
5090 REM
6000 REM the tag and the format of the file P$, named N$, into QT$ (the
6010 REM title), QA$ (the artist, the album, and the year), QF$ (the
6020 REM format), QL (the seconds, or -1), QLT$, QX (the frames of a
6030 REM Xing or VBRI header, or 0), QE (QL estimated), and QK (FNKIND)
6040 DEF PROCINFO(P$, N$)
6050   LOCAL Z
6060   QT$ = N$: QA$ = "": QF$ = "": QL = -1: QX = 0: QE = 0: QK = FNKIND(N$)
6070   AR$ = "": AL$ = "": YR$ = "": QLT$ = ""
6080   IF QK = 0 THEN ENDPROC
6085   IF LEN(P$) > 80 THEN QF$ = "No tag: BASIC opens paths of 80 characters": ENDPROC
6090   FE = 0: DOPEN#1, P$
6100   IF FE THEN ENDPROC
6110   Z = LOF(1)
6120   IF QK = 2 THEN PROCWAV(Z) ELSE PROCMP3(Z)
6130   DCLOSE#1
6140   IF QL >= 0 THEN QLT$ = FNT$(QL): IF QE THEN QLT$ = "~" + QLT$
6150   QA$ = AR$: IF AL$ <> "" AND QA$ <> "" THEN QA$ = QA$ + " - "
6160   QA$ = QA$ + AL$: IF YR$ <> "" AND QA$ <> "" THEN QA$ = QA$ + " "
6170   IF YR$ <> "" THEN QA$ = QA$ + "(" + YR$ + ")"
6180 ENDPROC
6190 REM an MP3 file: its ID3v2 tag, or else its ID3v1 tag, and its first frame
6200 DEF PROCMP3(Z)
6210   LOCAL A, B, B0, Q, FS, V1, VI, CR, H, CM, BI, SI, PD, M, KB, R, SPF, SD, F, VB, X, FL
6220   TA = 0: TT = 0
6230   IF Z >= 10 THEN IF BGET(1, 3) = 0x334449 THEN PROCID3
6240   A = TA
6250   IF Z >= A + 128 THEN SEEK#1, Z - 128: IF BGET(1, 3) = 0x474154 THEN V1 = 128: PROCID3V1
6260   SEEK#1, A: Q = A: FS = -1
6270   DO WHILE Q < Z - 4 AND Q < A + 4096
6280     B = BGET(1)
6290     IF B0 = 255 AND (B AND 0xE6) = 0xE2 AND (B AND 0x18) <> 8 THEN FS = Q - 1: EXIT
6300     B0 = B: Q = Q + 1
6310     IF PS = 1 AND TI - LP > 20000 THEN PROCPUMP
6320   LOOP
6330   IF FS < 0 THEN QF$ = "No MP3 frame": ENDPROC
6340   VI = (B >> 3) AND 3: CR = 0: IF (B AND 1) = 0 THEN CR = 2
6350   H = BGET(1): CM = BGET(1) >> 6: BI = H >> 4: SI = (H >> 2) AND 3: PD = (H >> 1) AND 1
6360   IF BI = 0 OR BI = 15 OR SI = 3 THEN QF$ = "No MP3 frame": ENDPROC
6370   M = -(VI <> 3): KB = BR(M, BI): R = RT(SI): IF VI = 2 THEN R = R / 2
6380   IF VI = 0 THEN R = R / 4
6390   SPF = 1152: SD = 32: IF CM = 3 THEN SD = 17
6400   IF M THEN SPF = 576: SD = 17: IF CM = 3 THEN SD = 9
6410   REM a Xing or Info header after the side information, or a VBRI header
6420   F = 0: VB = 0
6430   IF FS + 4 + CR + SD + 12 <= Z THEN
6440     SEEK#1, FS + 4 + CR + SD: X = BGET(1, 4)
6450     IF X = 0x676E6958 OR X = 0x6F666E49 THEN VB = X = 0x676E6958: IF FNBE(4) AND 1 THEN F = FNBE(4)
6460   ENDIF
6470   IF FS + 54 <= Z THEN SEEK#1, FS + 36: IF BGET(1, 4) = 0x49524256 THEN VB = -1: SEEK#1, FS + 50: F = FNBE(4)
6480   IF F > 0 THEN QL = F * SPF / R: QX = F
6490   IF F <= 0 THEN
6500     QL = (Z - FS - V1) * 8 / (KB * 1000)
6510     REM estimated when the next frame has another bit rate
6520     FL = INT(SPF / 8 * KB * 1000 / R) + PD
6530     IF FS + FL + 3 <= Z THEN SEEK#1, FS + FL: IF BGET(1) = 255 THEN X = BGET(1): QE = BGET(1) >> 4 <> BI
6540   ENDIF
6550   RESTORE 6620: FOR X = 0 TO VI: READ A$: NEXT: QF$ = A$ + " Layer III  "
6560   IF VB THEN QF$ = QF$ + "VBR  " ELSE QF$ = QF$ + STR$(KB) + " kbit/s  "
6570   RESTORE 6630: FOR X = 0 TO CM: READ A$: NEXT
6580   QF$ = QF$ + STR$(R / 1000) + " kHz  " + A$
6590 ENDPROC
6600 REM the versions, 0 to 3 (1 is no version), and the channel modes
6620 DATA "MPEG-2.5", "", "MPEG-2", "MPEG-1"
6630 DATA "stereo", "joint stereo", "dual channel", "mono"
6640 REM an ID3v2 tag, after its "ID3": TA the start of the audio, and the
6650 REM frames of the title, the artist, the album, and the year
6660 DEF PROCID3
6670   LOCAL V, FL, S, I, E, P, HD, ID, N, G
6680   V = BGET(1): I = BGET(1): FL = BGET(1): S = FNSS
6690   TA = 10 + S: IF FL AND 16 THEN TA = TA + 10
6700   IF V < 2 OR V > 4 OR (FL AND 128) THEN ENDPROC
6710   E = 10 + S: P = 10: HD = 10: IF V = 2 THEN HD = 6
6720   IF FL AND 64 THEN IF V = 3 THEN P = P + 4 + FNBE(4) ELSE P = P + FNSS
6730   DO WHILE P + HD <= E AND G < 4
6740     SEEK#1, P
6750     IF V = 2 THEN ID = BGET(1, 3): N = FNBE(3) ELSE ID = BGET(1, 4): IF V = 4 THEN N = FNSS ELSE N = FNBE(4)
6760     IF ID = 0 THEN EXIT
6770     IF V > 2 THEN I = BGET(1, 2)
6780     IF ID = 0x32544954 OR ID = 0x325454 THEN QT$ = FNTX$(N): G = G + 1: TT = 1
6790     IF ID = 0x31455054 OR ID = 0x315054 THEN AR$ = FNTX$(N): G = G + 1
6800     IF ID = 0x424C4154 OR ID = 0x4C4154 THEN AL$ = FNTX$(N): G = G + 1
6810     IF ID = 0x52455954 OR ID = 0x43524454 OR ID = 0x455954 THEN YR$ = LEFT$(FNTX$(N), 4): G = G + 1
6820     P = P + HD + N
6830     IF PS = 1 AND TI - LP > 20000 THEN PROCPUMP
6840   LOOP
6850   IF QT$ = "" THEN QT$ = N$: TT = 0
6860 ENDPROC
6870 REM an ID3v1 tag, after its "TAG", for what the ID3v2 tag did not have
6880 DEF PROCID3V1
6890   LOCAL A$
6900   A$ = FNLAT$(30): IF TT = 0 AND A$ <> "" THEN QT$ = A$
6910   A$ = FNLAT$(30): IF AR$ = "" THEN AR$ = A$
6920   A$ = FNLAT$(30): IF AL$ = "" THEN AL$ = A$
6930   A$ = FNLAT$(4): IF YR$ = "" THEN YR$ = A$
6940 ENDPROC
6950 REM a WAV file: its fmt chunk and its data chunk
6960 DEF PROCWAV(Z)
6970   LOCAL P, ID, N, TG, CH, R, BT, X, M$
6980   QF$ = "Not a WAV file"
6990   IF Z < 12 THEN ENDPROC
7000   IF BGET(1, 4) <> 0x46464952 THEN ENDPROC
7010   X = BGET(1, 4): IF BGET(1, 4) <> 0x45564157 THEN ENDPROC
7020   P = 12
7030   DO WHILE P + 8 <= Z
7040     SEEK#1, P: ID = BGET(1, 4): N = BGET(1, 4): IF N < 0 THEN N = N + 4294967296
7050     IF ID = 0x20746D66 AND N >= 16 THEN TG = BGET(1, 2): CH = BGET(1, 2): R = BGET(1, 4): X = BGET(1, 4): X = BGET(1, 2): BT = BGET(1, 2)
7060     IF ID = 0x61746164 THEN EXIT
7070     P = P + 8 + N + N - 2 * INT(N / 2)
7080   LOOP
7090   IF ID <> 0x61746164 OR R = 0 OR CH = 0 OR BT = 0 THEN ENDPROC
7100   QL = N / (R * CH * BT / 8)
7110   M$ = "mono": IF CH = 2 THEN M$ = "stereo"
7120   QF$ = "WAV  " + STR$(BT) + " bits  " + STR$(R / 1000) + " kHz  " + M$
7130   IF TG <> 1 THEN QF$ = "WAV, not PCM"
7140 ENDPROC
7150 REM
8000 REM the text of an ID3v2 frame of N bytes: Latin-1, UTF-16 with its byte
8010 REM order mark, UTF-16 big endian, or UTF-8, up to its first 0, with ?
8020 REM for a character outside ASCII
8030 DEF FNTX$(N)
8040   LOCAL E, B, X, R$, BE
8050   IF N < 1 THEN = ""
8060   E = BGET(1): N = N - 1: IF N > 160 THEN N = 160
8070   IF E = 1 AND N >= 2 THEN B = BGET(1): X = BGET(1): N = N - 2: BE = B = 254
8080   IF E = 2 THEN BE = -1
8090   IF E = 1 OR E = 2 THEN
8100     DO WHILE N >= 2 AND LEN(R$) < 66
8110       B = BGET(1): X = BGET(1): N = N - 2
8120       IF BE THEN X = B * 256 + X ELSE X = X * 256 + B
8130       IF X = 0 THEN EXIT
8140       IF X < 0xDC00 OR X > 0xDFFF THEN R$ = R$ + FNCH$(X)
8150     LOOP
8160   ELSE
8170     DO WHILE N > 0 AND LEN(R$) < 66
8180       B = BGET(1): N = N - 1
8190       IF B = 0 THEN EXIT
8200       IF E <> 3 OR B < 128 OR B >= 192 THEN R$ = R$ + FNCH$(B)
8210     LOOP
8220   ENDIF
8230 = R$
8240 REM N bytes of Latin-1, up to the first 0, without the blanks at the end
8250 DEF FNLAT$(N)
8260   LOCAL I, B, D, R$
8270   FOR I = 1 TO N
8280     B = BGET(1): IF B = 0 THEN D = 1
8290     IF D = 0 THEN R$ = R$ + FNCH$(B)
8300   NEXT
8310   DO WHILE RIGHT$(R$, 1) = " ": R$ = LEFT$(R$, LEN(R$) - 1): LOOP
8320 = R$
8330 DEF FNCH$(B) = CHR$(B + (B < 32 OR B > 126) * (B - 63))
8340 REM N bytes, the first the highest; and a syncsafe number of 4 bytes
8350 DEF FNBE(N)
8360   LOCAL I, X
8370   FOR I = 1 TO N: X = X * 256 + BGET(1): NEXT
8380 = X
8390 DEF FNSS
8400   LOCAL I, X
8410   FOR I = 1 TO 4: X = X * 128 + (BGET(1) AND 127): NEXT
8420 = X
8430 REM 1 for an MP3 file, 2 for a WAV file, by the name; 0 else
8440 DEF FNKIND(N$)
8450   LOCAL E$
8460   E$ = FNUP$(RIGHT$(N$, 4))
8470   IF E$ = ".MP3" THEN = 1
8480   IF E$ = ".WAV" THEN = 2
8490 = 0
8500 DEF FNUP$(S$)
8510   LOCAL I, K, R$
8520   IF S$ = "" THEN = ""
8530   FOR I = 1 TO LEN(S$)
8540     K = ASC(MID$(S$, I, 1)): IF K >= 97 AND K <= 122 THEN K = K - 32
8550     R$ = R$ + CHR$(K)
8560   NEXT
8570 = R$
8580 DEF FNJOIN$(F$, N$)
8590   IF F$ = "" THEN = N$
8600 = F$ + "/" + N$
8610 REM a size in B, KB, MB, or GB, with one decimal
8620 DEF FNSIZE$(Z)
8630   LOCAL U$, D, X
8640   IF Z < 1024 THEN = STR$(Z) + " B"
8650   U$ = " KB": D = 1024
8660   IF Z >= 1048576 THEN U$ = " MB": D = 1048576
8670   IF Z >= 1073741824 THEN U$ = " GB": D = 1073741824
8680   X = INT(Z * 10 / D + 0.5)
8690 = STR$(INT(X / 10)) + "." + STR$(X MOD 10) + U$
8700 REM seconds as M:SS, or H:MM:SS
8710 DEF FNT$(S)
8720   LOCAL H, M, A$
8730   S = INT(S): H = INT(S / 3600): M = INT(S / 60) MOD 60: A$ = STR$(M)
8740   IF H THEN A$ = STR$(H) + ":" + RIGHT$("0" + A$, 2)
8750 = A$ + ":" + RIGHT$("0" + STR$(S MOD 60), 2)
8760 REM the message of an error of the core
8770 DEF FNERR$(R)
8780   IF R = -102 AND GK = 1 THEN = "Not an MP3 file"
8790   IF R = -102 THEN = "Not a WAV file"
8800   IF R = -103 THEN = "Not PCM of 8 or 16 bits, mono or stereo"
8810   IF R = -104 THEN = "A rate outside 1000 to 48000 Hz"
8820   IF R = -105 THEN = "A WAV file without samples"
8830   IF R = -106 THEN = "No card in the slot"
8835   IF R = -107 THEN = "MPEG Layer I or II, which nice_mp3 does not play"
8840   IF R <= -100 THEN = "Error " + STR$(-R) + " of the core"
8850 = "File error " + STR$(-R)
8860 REM
9000 REM the errors of the card and the files go on, with FE and EM$ set
9010 IF ER = 4 OR ER = 5 OR ER = 112 THEN EM$ = DS$: FE = ER: RESUME NEXT
9020 IF ER = 2 OR ER = 3 OR ER = 6 OR ER = 7 OR ER = 118 THEN EM$ = ERR$(ER): FE = ER: RESUME NEXT
9030 TRAP: CURSOR ON: BACKGROUND 0: FOREGROUND 15: CURSOR 0, 31
9040 PRINT: PRINT ERR$(ER); " in "; EL: END
