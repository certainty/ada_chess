------------------------------------------------------------------------------
-- Evaluation function: material, piece-square tables, mobility, king
-- safety, pawn structure, bishop pair, and rook file bonuses.
-- Ported from Haskell Chess.Engine (evaluate and its helpers).
------------------------------------------------------------------------------

with Chess;
with Chess.Engine.Bitboards;
with Chess.Engine;

package Chess.Engine.Eval
   with SPARK_Mode => On
is
   use Chess.Engine.Bitboards;

   -- Material value of each piece kind (centipawns).
   function Piece_Value (Kind : Kind_Type) return Integer;

   -- Total evaluation from the perspective of the side to move.
   -- Positive means the side to move is ahead.
   function Evaluate (Pos : Position_Type) return Integer;

   -- Individual score components (exposed for testing).
   function Mobility_Score (Pos : Position_Type; Color : Color_Type) return Integer;
   function King_Safety_Score (Pos : Position_Type; Color : Color_Type) return Integer;
   function Pawn_Structure_Score (Pos : Position_Type; Color : Color_Type) return Integer;
   function Bishop_Pair_Score (Pos : Position_Type; Color : Color_Type) return Integer;
   function Rook_File_Score (Pos : Position_Type; Color : Color_Type) return Integer;

end Chess.Engine.Eval;
