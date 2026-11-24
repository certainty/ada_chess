with Ada.Text_IO;
with Ada.Characters.Handling;

package body Board is
   procedure Print (V : View) is
      procedure Print_Files is
      begin
         for file in File_Type loop
            Ada.Text_IO.Put (file & " ");
         end loop;
         Ada.Text_IO.Put_Line ("");
      end Print_Files;

      function Display_Piece(P: Piece) return String is
         Result : String := " ";
      begin
         Result := (case P.Kind is
                       when None => " ",
                       when Pawn => "p",
                       when Knight => "k",
                       when Bishop => "b",
                       when Rook => "r",
                       when Queen => "q",
                       when King => "k");
         if P.Color = Black then
            return Result;
         else
            return Ada.Characters.Handling.To_Upper (Result);
         end if;
      end Display_Piece;

      P : Piece;
   begin
      for rank in reverse Rank_Type loop
         Ada.Text_IO.Put (rank & " ");
         for file in File_Type loop
            Ada.Text_IO.Put (Display_Piece (V.Squares(file, rank)) & " ");
         end loop;
         Ada.Text_IO.Put_Line ("");
      end loop;
      Ada.Text_IO.Put ("  ");
      Print_Files;
   end Print;
end Board;
