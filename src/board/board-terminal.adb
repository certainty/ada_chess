with Ada.Wide_Wide_Text_IO;
with Ada.Text_IO;

package body Board.Terminal is
   procedure Print (V : View) is

      function Display_Piece (P : Piece) return Wide_Wide_String is
         Result : Wide_Wide_String := " ";
      begin
         if P.Color = Black then
            Result :=
              (case P.Kind is
                  when None   => " ",
                  when Pawn   => "♟",
                  when Knight => "♞",
                  when Bishop => "♝",
                  when Rook   => "♜",
                  when Queen  => "♛",
                  when King   => "♚");
         else
            Result :=
              (case P.Kind is
                  when None   => " ",
                  when Pawn   => "♙",
                  when Knight => "♘",
                  when Bishop => "♗",
                  when Rook   => "♖",
                  when Queen  => "♕",
                  when King   => "♔");
         end if;
         return Result;
      end Display_Piece;
   begin
      for rank in reverse Rank_Type loop
         Ada.Text_IO.Put (rank & " ");
         for file in File_Type loop
            Ada.Wide_Wide_Text_IO.Put
              (Display_Piece (V.Squares (file, rank)) & " ");
         end loop;
         Ada.Text_IO.Put_Line ("");
      end loop;
      Ada.Text_IO.Put ("  ");
   end Print;
end Board.Terminal;
