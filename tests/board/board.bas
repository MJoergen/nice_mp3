10 HIMEM = 0x16000: T = TI: LOAD "MP3TEST/MP3CORE.BIN": T = TI - T
20 C = 0x16000: P = C + 16: PRINT "LOAD"; INT(T / 1000); "MS INIT"; USR(C)
30 FOR F = 1 TO 6: READ N$: PROCPLAY(N$, -1): NEXT
40 PROCPLAY("N128.MP3", 15): PROCPLAY("NONE.MP3", -1)
50 HALT
60 DATA SIN.MP3, HE44.MP3, M2.MP3, N320.MP3, N128.MP3, S16.WAV
100 REM a counter's change since A, of 32 bits
110 DEF FNDIFF(V, A)
120   LOCAL D
130   D = V - A: IF D < 0 THEN D = D + 4294967296
140 = D
200 REM plays the file N$ of MP3TEST, from the second S if S >= 0, and
210 REM prints its rate, the seconds it took, its underruns, the share
220 REM of the processor in Play, and the cycles an instruction there
230 DEF PROCPLAY(N$, S)
240   LOCAL I, M$, R, T, K, J, A, B
250   M$ = "MP3TEST/" + N$
260   FOR I = 1 TO LEN(M$): POKE P + I - 1, ASC(MID$(M$, I, 1)): NEXT: POKE P + LEN(M$), 0
270   R = USR(C + 1, P): PRINT N$; " RATE"; R;
280   IF R < 0 THEN PRINT: ENDPROC
290   IF S >= 0 THEN PRINT " SEEK"; S; " ="; USR(C + 4, S, 0);
300   T = TI
310   DO
320     A = PEEK(0xFFFFFF40): B = PEEK(0xFFFFFF42): R = USR(C + 2)
330     K = K + FNDIFF(PEEK(0xFFFFFF40), A): J = J + FNDIFF(PEEK(0xFFFFFF42), B)
340   LOOP UNTIL R < 0
350   T = TI - T
360   PRINT " END"; R; " SECONDS"; INT(T / 100000) / 10; " UNDERRUNS"; USR(C + 7);
370   PRINT " PLAY"; INT(K / T + 0.5); "% CPI"; INT(K / J * 100 + 0.5) / 100
380 ENDPROC
