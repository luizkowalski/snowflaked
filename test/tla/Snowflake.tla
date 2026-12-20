----------------------------- MODULE Snowflake -----------------------------
EXTENDS Integers, Sequences, FiniteSets

CONSTANTS Generators, Callers, MaxTime
VARIABLES state, pending, history

TimeSlots == 4
MachineSlots == 1024
SequenceSlots == 4

Machine(g) == g
SharedMachine(g) == 0

InRange(ms) == ms < TimeSlots
Unchecked(ms) == TRUE

Encode(ms, machine, seq) ==
    ((ms % TimeSlots) * MachineSlots + machine) * SequenceSlots + seq

Timestamp(id) == id \div (MachineSlots * SequenceSlots)
MachineId(id) == (id \div SequenceSlots) % MachineSlots
Sequence(id) == id % SequenceSlots

Idle == [ms |-> -1, seq |-> 0]

Fresh == [ms |-> 0, seq |-> 1]

Initialize(active) ==
    /\ state = [g \in Generators |-> IF g \in active THEN Fresh ELSE Idle]
    /\ pending = [g \in Generators |-> [c \in Callers |-> Idle]]
    /\ history = [g \in Generators |-> <<>>]

Init == Initialize(Generators)
ForkInit == Initialize({0})

Start(g) ==
    /\ state' = [state EXCEPT ![g] = Fresh]
    /\ pending' = [pending EXCEPT ![g] = [c \in Callers |-> Idle]]
    /\ UNCHANGED history

Read(g, c) ==
    /\ state[g] # Idle
    /\ pending[g][c] = Idle
    /\ pending' = [pending EXCEPT ![g][c] = state[g]]
    /\ UNCHANGED <<state, history>>

Commit(g, before, now) ==
    LET seq == IF now > before.ms THEN 0 ELSE before.seq
        id == Encode(now, Machine(g), seq)
    IN  /\ now > before.ms \/ seq # 0
        /\ state' = [state EXCEPT ![g] = [ms |-> now, seq |-> (seq + 1) % SequenceSlots]]
        /\ IF InRange(now)
           THEN history' = [history EXCEPT ![g] = Append(@, [ms |-> now, id |-> id])]
           ELSE UNCHANGED history

Attempt(g, c, now) ==
    LET before == pending[g][c]
    IN  /\ before # Idle
        /\ pending' = [pending EXCEPT ![g][c] = Idle]
        /\ IF now < before.ms \/ before # state[g]
           THEN UNCHANGED <<state, history>>
           ELSE Commit(g, before, now)

Next ==
    \E g \in Generators, c \in Callers :
        \/ Read(g, c)
        \/ \E now \in 0..MaxTime : Attempt(g, c, now)

ForkNext ==
    \/ Next
    \/ \E g \in Generators : state[g] = Idle /\ history[0] # <<>> /\ Start(g)

RestartNext ==
    \/ Next
    \/ \E g \in Generators : history[g] # <<>> /\ Start(g)

Ids(g) == {history[g][i].id : i \in DOMAIN history[g]}

Unique ==
    /\ \A g \in Generators : Cardinality(Ids(g)) = Len(history[g])
    /\ \A g, h \in Generators : g # h => Ids(g) \cap Ids(h) = {}

Increasing ==
    \A g \in Generators :
        \A i \in 2..Len(history[g]) : history[g][i - 1].id < history[g][i].id

ValidFields ==
    \A g \in Generators : \A i \in DOMAIN history[g] :
        LET entry == history[g][i]
            prior == IF i = 1 THEN [ms |-> 0, id |-> 0] ELSE history[g][i - 1]
        IN  /\ Timestamp(entry.id) = entry.ms
            /\ MachineId(entry.id) = Machine(g)
            /\ Sequence(entry.id) = IF entry.ms = prior.ms THEN Sequence(prior.id) + 1 ELSE 0
=============================================================================
