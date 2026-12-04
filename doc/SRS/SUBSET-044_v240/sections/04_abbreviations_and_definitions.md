# **4 ABBREVIATIONS AND DEFINITIONS**

## **4.1 Introduction**

Terms and abbreviations defined by reference [N17], although used in this document, may not be mentioned in the following lists. If listed, they are in agreement with [N17].

Further abbreviations and definitions commonly used for Euroloop are added and used in this document.

Further abbreviations and definitions explicitly used for Eurobalise, although used in this document, may not be mentioned in the following lists. If listed, they are in agreement with [N6].

## **4.2 Abbreviations**

|**Abbreviation**|**Explanation**|
|---|---|
|AC|AlternatingCurrent|
|AU|Antenna Unit|
|BER|Bit Error Ratio|
|BPSK|BinaryPhase Shift Keying|
|BTM|Balise Transmission Module or Eurobalise Transmission Module(see[N6])|
|CCK|ChipClock|
|CDMA|Code Division Multiple Access|
|CENELEC|Comité Européen de Normalisation Electrotechnique<br>(engl: European Committee for Electrotechnical Standardization)|
|CHS|ChipSequence|
|cps|chipsper second|
|CR|ChipRate|
|CRNB|Co-channel Rejection for Narrow Band signals|
|CRWB|Co-channel Rejection for Wide Band signals|
|DBP|Deactivation Bit Pattern|
|DBPL|Differential Bi-Phase-Level|
|DBPSK|Differential BinaryPhase Shift Keying|
|DC|Direct Current|
|DI|Distortion Immunity|
|DRP|Dynamic Receiver Performance|
|DS|Direct Sequence|
|DSSS|Direct Sequence Spread Spectrum|
|EC|European Community|
|ELC|EuroloopLeakyCable(Leakycable incl. termination)|
|ELS|EuroloopSubsystem|

<!-- end of page 11 -->

|**Abbreviation**|**Explanation**|
|---|---|
|EMC|Electro Magnetic Compatibility|
|EN|European Standard|
|EOLM|End of LoopMarker|
|ERA|EuroloopReference Antenna|
|ERT|ELC Reference Tool|
|ERTMS|European Rail Traffic Management System|
|ETCS|European Train Control System, which itself is a SUBSET of the ERTMS|
|EXNOR|Exclusive NOR Gate(Q =(AΛB)V(AΛB))|
|FDMA|FrequencyDivision Multiple Access|
|FFFIS|Form Fit Function Interface Specification|
|FH|FrequencyHopping|
|FHDS|FrequencyHoppingDirect Sequence|
|FRS|Functional Requirements Specification|
|FSK|FrequencyShift Keying|
|GSM-R|Global System for Mobile communication for Railways applications|
|ICNIRP|International Commission on Non-IonizingRadiation Protection|
|IEC|International Electrotechnical Commission|
|IMI|Inter-Modulation Immunity|
|LD|LoopDecoder|
|LEU|Line side Electronic Unit|
|LOOMO|LoopModem|
|Loop|Short for Euroloop|
|LR|LoopReceiver|
|LTM|LoopTransmission Module|
|MFP|Magnetic Field Probe|
|MTIE|Maximum Time Interval Error|
|MTTF|Mean Time To Failure|
|NID_LOOP|EuroloopIdentification Number|
|OE|On-board Equipment(of ELS)|
|PG|ProcessingGain|
|PLL|Phase Lock Loop|
|PN|Pseudo-Noise|
|PSK|Phase Shift Keying|
|Q_LOOPDIR|Qualifier to indicate the direction of the LoopSection|
|Q_SSCODE|Number of the Spread Spectrum Code|

<!-- end of page 12 -->

|**Abbreviation**|**Explanation**|
|---|---|
|QoI|Qualityof Installation|
|QoIM|Qualityof Installation for Movingtrains|
|QoIS|Qualityof Installation for trains at Standstill|
|RAM|Reliability, Availabilityand Maintainability|
|RAMS|Reliability, Availability, Maintainabilityand Safety|
|RBC|Radio Block Centre|
|R-CDMA|Random CDMA|
|RF|Radio Frequency|
|RMS|Root Mean Square|
|RSRL|Reduced Size Reference Loop|
|SIR|Signal-to-Interference Ratio|
|SRS|System Requirements Specification|
|SSB|Single Side Band|
|SSCode|Spread Spectrum Code|
|TBC|To Be Confirmed|
|TBD|To Be Determined|
|TCFE|Tolerable Centre FrequencyError|
|TCRE|Tolerable ChipRate Error|
|TDMA|Time Division Multiple Access|
|TE|Trackside Equipment(of ELS)|
|THR|Tolerable Hazard Rate|
|TSI|Technical Specification for Interoperability|

**Table 4-1: Abbreviations**

<!-- end of page 13 -->

## **4.3 Definitions**

|**Term**|**Definition**|
|---|---|
|Activation Signal|Signal compliant with the specification of Interface „A4‟ in [N6] used to<br>activate the LOOMO.|
|Air Gap|Space between Euroloop Leaky Cable (ELC) function and Antenna<br>Unit(AU)function(see sub-clause 6.8).|
|Antenna Unit|Antenna preferably suited to commonly transmit and/or receive<br>Eurobalise, Euroloop, and activation signals through the airgap.|
|Barker Code|A Barker code is a string of digits<br>1<br>0,<br>_i_<sup>_a_</sup><br>of length_l_<br>2 such that<br>1<br>1<br>2<br>1<br>2<br>1<br>_k_<br>_l_<br>_i_<br>_k_<br>_i_<br>_i_<br>_a_<br>_a_<br>)<br>(<br>)<br>(<br>for all 1<br> _k_<_l_ (see sub-clause 6.3.4).|
|Corruption|Transmission of an erroneous telegram interpretable as correct.|
|Cross-Talk|Synonym for “insertion”.|
|Deletion|The lack of reception along a whole Loop Section, and/or creation of<br>unacceptable delayof data.|
|End of Loop Marker|An Eurobalise that is to announce the beginning or ending of an Eu-<br>roloop by transmission of an End-of-Loop-Marker Packet to the On-<br>board Equipment.|
|End of Loop Marker<br>Packet|This is a set of information attributed to the Euroloop (see sub-clause<br>5.2.2).|
|Eurobalise functionality|This is the term used for all functions needed to transfer the End of<br>Loop Marker (EOLM) packet from the Trackside to the On-board<br>Equipment and to allow activation of the Euroloop (see sub-clause<br>5.2.2).|
|Euroloop functionality|Term used for the whole functionality to transmit Euroloop telegrams<br>from the Trackside Equipment (see clause 6) to the On-board Equip-<br>ment(see clause 7).|
|Euroloop telegram|This is a bit stream in a coded form containing a Loop message (see<br>sub-clause 6.3.4 of this document and[N6]).|
|Frequency Band|Continuous range of frequencies extending between two frequency<br>limits.|
|Immunity|The ability of a device, equipment or system to perform without deg-<br>radation in the presence of an electromagnetic disturbance or inter-<br>ference.|
|In-fill Information|Data that is transmitted from track to train at locations other than at<br>main signals. For example, it informs the train that the signal ahead<br>has cleared.|
|Insertion|Erroneous reporting of a Loop telegram in a different track or from<br>another loopin the same track, i.e., cross talk.|
|Interfering Signal|A signal that impairs the reception of a wanted signal.|

<!-- end of page 14 -->

|**Term**|**Definition**|
|---|---|
|LTM Function|Sum of Loop Receiver (LR) Function and Loop Decoder (LD) Func-<br>tion.|
|Kernel|The core of the ERTMS/ETCS On-board Equipment.|
|Kernel Interface|This is a company specific On-board interface that links the LTM<br>Function with the ERTMS / ETCS Kernel.|
|Lineside Electronic Unit<br>(LEU)|A trackside electronic unit that interfaces the national trackside signal-<br>ling/ interlockingequipment with Eurobalise and Euroloop.|
|Loop|Track mounted device for the transmission of data between track-to-<br>train.|
|Loop Message|The message to be transmitted by an Euroloop subsystem, defined in<br>[N10]. It consists of a single Eurolooptelegram.|
|Loop Modem<br>(LOOMO)|The signal generating part of the Trackside Equipment (see also sub-<br>clause 6.1.1, 6.3, and 6.7).|
|Loop Section|Range of x-positions of the centre of the Antenna Unit function be-<br>tween the input of the ELC and its termination, where, from the layout<br>point of view, the Euroloop is expected to perform with a Quality of<br>Installation(QoI)accordingto sub-clause 6.10.9.|
|Loop Signal|An up-link signal contained in the magnetic field of the air gap. It is<br>generated by the Trackside Equipment and carries an Euroloop tele-<br>gram(see also sub-clause 6.8.3).|
|On-board Equipment<br>(OE)|Term used for the equipment installed in the engine that consists of<br>the Antenna Unit (AU) function, the Loop Receiver (LR) function, and<br>the LoopDecoder(LD)function.|
|Trackside Equipment<br>(TE)|Term used for the equipment along trackside consisting of the data<br>transmission equipment interconnecting the Lineside Electronic Unit<br>(LEU) with the Loop Modem (LOOMO), the LOOMO, the jumper ca-<br>ble between the LOOMO and the Euroloop Leaky Cable (ELC), and<br>the ELC that includes its termination.|

**Table 4-2: Definitions**

<!-- end of page 15 -->
