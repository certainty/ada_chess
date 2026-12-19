------------------------------------------------------------------------------
-- UI-side board representation, decoupled from the engine internals.
-- Ported from the Haskell UI/Gui/BoardViewModel.hs, adapted to the current
-- engine interface.
--
-- The engine Position (bitboards) remains the single source of truth, but
-- the view never queries it per frame: this package presents the board as
-- a plain array of square slots plus the UI state the view needs
-- (orientation, selection, legal targets, check highlight, last move).
-- The translation from engine position to view model happens once per
-- move in the GUI layer (Sync_View in Ui.Gui), so this package depends
-- only on the shared Chess domain types -- not on Chess.Engine internals.
-- Engine internals are never coupled to the view.
------------------------------------------------------------------------------

with Chess;

package Ui.Board_View
is
   use Chess;

   -- Which side of the board is rendered at the bottom.
   type Orientation_Type is (Light_Bottom, Dark_Bottom);

   subtype Board_Index is Natural range 0 .. 63;

   -- Piece placement as a plain array of square slots, indexed by
   -- Square_Index. Square_Ref is the array view Chess keeps for
   -- rendering; the view reads it directly instead of querying the
   -- engine per square.
   type Piece_Board is array (Board_Index) of Square_Ref;

   -- Legal target squares of the selected piece, as one boolean per
   -- square. This is display state only; materializing the actual move
   -- stays on the engine side (once per click, in the GUI layer).
   type Target_Set is array (Board_Index) of Boolean;

   -- A piece move animation in progress. The piece slides from the
   -- source square to the target square over Duration seconds, with
   -- ease-out cubic interpolation for natural deceleration.
   type Move_Animation is record
      Piece    : Piece_Type;
      From     : Square_Type;
      To       : Square_Type;
      Elapsed  : Float := 0.0;  -- seconds since animation started
      Duration : Float := 0.25; -- total animation duration in seconds
   end record;

   -- UI-side representation of the board. The view renders from this
   -- record and reads input against it; it never touches Position_Type.
   type View_Model is record
      Pieces         : Piece_Board := [others => (Is_Occupied => False)];
      Orientation    : Orientation_Type := Light_Bottom;
      Selected       : Boolean := False;
      Selected_Sq    : Square_Type := (File => A, Rank => 1);
      Target_Squares : Target_Set := [others => False];
      Check_Valid    : Boolean := False;
      Check_Sq       : Square_Type := (File => A, Rank => 1);
      Last_Move      : Boolean := False;
      Last_From      : Square_Type := (File => A, Rank => 1);
      Last_To        : Square_Type := (File => A, Rank => 1);
      Animation_Active : Boolean := False;
      Animation        : Move_Animation;
   end record;

   -- The view slot for a square (piece placement lookup).
   function Slot_At (VM : View_Model; Sq : Square_Type) return Square_Ref is
     (VM.Pieces (Square_Index (Sq)));

   -- Whether Sq is a legal target of the selected piece.
   function Is_Target (VM : View_Model; Sq : Square_Type) return Boolean is
     (VM.Target_Squares (Square_Index (Sq)));

   -- Clear the selection and its legal targets.
   procedure Clear_Selection (VM : in out View_Model);

end Ui.Board_View;
