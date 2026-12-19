------------------------------------------------------------------------------
-- UI-side board representation (body).
------------------------------------------------------------------------------

package body Ui.Board_View
is

   procedure Clear_Selection (VM : in out View_Model) is
   begin
      VM.Selected := False;
      VM.Target_Squares := [others => False];
   end Clear_Selection;

end Ui.Board_View;
