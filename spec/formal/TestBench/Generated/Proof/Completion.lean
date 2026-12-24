import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.ActivationMonitor
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.BoundaryMonitor
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.TxModel
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.RxModel
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.DebugMonitor
import mac_top_pack_unpack_pilot.spec.formal.TestBench.User.Proof.Environment
import Vera2.TestBench.ProofCheck

/-! Final generated checks for all user-supplied certificates. -/

namespace mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.Completion

namespace ActivationMonitor

theorem correctness (p : Params) :
    Generated.Proof.ActivationMonitor.Correctness
      (User.Impl.ActivationMonitor.implementation p) :=
  User.Proof.ActivationMonitor.correctness p

theorem observe (p : Params) :
    Generated.Proof.ActivationMonitor.CorrectlyComputed
      (User.Impl.ActivationMonitor.implementation p) :=
  (correctness p).observe

theorem sound (p : Params) :
    Generated.Proof.ActivationMonitor.Sound
      (User.Impl.ActivationMonitor.implementation p) :=
  (correctness p).sound

theorem complete (p : Params) :
    Generated.Proof.ActivationMonitor.Complete
      (User.Impl.ActivationMonitor.implementation p) :=
  (correctness p).complete

end ActivationMonitor

namespace BoundaryMonitor

theorem correctness (p : Params) :
    Generated.Proof.BoundaryMonitor.Correctness
      (User.Impl.BoundaryMonitor.implementation p) :=
  User.Proof.BoundaryMonitor.correctness p

theorem observe (p : Params) :
    Generated.Proof.BoundaryMonitor.CorrectlyComputed
      (User.Impl.BoundaryMonitor.implementation p) :=
  (correctness p).observe

theorem sound (p : Params) :
    Generated.Proof.BoundaryMonitor.Sound
      (User.Impl.BoundaryMonitor.implementation p) :=
  (correctness p).sound

theorem complete (p : Params) :
    Generated.Proof.BoundaryMonitor.Complete
      (User.Impl.BoundaryMonitor.implementation p) :=
  (correctness p).complete

end BoundaryMonitor

namespace TxModel

theorem correctness (p : Params) :
    Generated.Proof.TxModel.Correctness
      (User.Impl.TxModel.implementation p) :=
  User.Proof.TxModel.correctness p

theorem observe (p : Params) :
    Generated.Proof.TxModel.CorrectlyComputed
      (User.Impl.TxModel.implementation p) :=
  (correctness p).observe

theorem sound (p : Params) :
    Generated.Proof.TxModel.Sound
      (User.Impl.TxModel.implementation p) :=
  (correctness p).sound

theorem complete (p : Params) :
    Generated.Proof.TxModel.Complete
      (User.Impl.TxModel.implementation p) :=
  (correctness p).complete

end TxModel

namespace RxModel

theorem correctness (p : Params) :
    Generated.Proof.RxModel.Correctness
      (User.Impl.RxModel.implementation p) :=
  User.Proof.RxModel.correctness p

theorem observe (p : Params) :
    Generated.Proof.RxModel.CorrectlyComputed
      (User.Impl.RxModel.implementation p) :=
  (correctness p).observe

theorem sound (p : Params) :
    Generated.Proof.RxModel.Sound
      (User.Impl.RxModel.implementation p) :=
  (correctness p).sound

theorem complete (p : Params) :
    Generated.Proof.RxModel.Complete
      (User.Impl.RxModel.implementation p) :=
  (correctness p).complete

end RxModel

namespace DebugMonitor

theorem correctness (p : Params) :
    Generated.Proof.DebugMonitor.Correctness
      (User.Impl.DebugMonitor.implementation p) :=
  User.Proof.DebugMonitor.correctness p

theorem observe (p : Params) :
    Generated.Proof.DebugMonitor.CorrectlyComputed
      (User.Impl.DebugMonitor.implementation p) :=
  (correctness p).observe

theorem sound (p : Params) :
    Generated.Proof.DebugMonitor.Sound
      (User.Impl.DebugMonitor.implementation p) :=
  (correctness p).sound

theorem complete (p : Params) :
    Generated.Proof.DebugMonitor.Complete
      (User.Impl.DebugMonitor.implementation p) :=
  (correctness p).complete

end DebugMonitor

theorem correctness (p : Params) :
    Generated.Proof.Environment.Correctness p :=
  User.Proof.Environment.correctness p

theorem observe (p : Params) :
    Generated.Proof.Environment.CorrectlyComputed p :=
  (correctness p).observe

theorem sound (p : Params) : Generated.Proof.Environment.Sound p :=
  (correctness p).sound

theorem complete (p : Params) : Generated.Proof.Environment.Complete p :=
  (correctness p).complete

run_cmd
  Vera.TestBench.ProofCheck.checkAxioms
    ``ActivationMonitor.correctness
run_cmd
  Vera.TestBench.ProofCheck.checkAxioms
    ``BoundaryMonitor.correctness
run_cmd
  Vera.TestBench.ProofCheck.checkAxioms
    ``TxModel.correctness
run_cmd
  Vera.TestBench.ProofCheck.checkAxioms
    ``RxModel.correctness
run_cmd
  Vera.TestBench.ProofCheck.checkAxioms
    ``DebugMonitor.correctness
run_cmd
  Vera.TestBench.ProofCheck.checkAxioms
    ``correctness

end mac_top_pack_unpack_pilot.spec.formal.TestBench.Generated.Proof.Completion
