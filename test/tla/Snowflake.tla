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

Init ==
    /\ state = [g \in Generators |-> Fresh]
    /\ pending = [g \in Generators |-> [c \in Callers |-> Idle]]
    /\ history = [g \in Generators |-> <<>>]

Start(g) ==
    /\ state' = [state EXCEPT ![g] = Fresh]
    /\ pending' = [pending EXCEPT ![g] = [c \in Callers |-> Idle]]
    /\ UNCHANGED history

Read(g, c) ==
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
            prior == history[g][i - 1]
        IN  /\ Timestamp(entry.id) = entry.ms
            /\ MachineId(entry.id) = Machine(g)
            /\ Sequence(entry.id) =
                   CASE i > 1 /\ entry.ms = prior.ms -> Sequence(prior.id) + 1
                     [] entry.ms = Fresh.ms         -> Fresh.seq
                     [] OTHER                       -> 0
=============================================================================
