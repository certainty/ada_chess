------------------------------------------------------------------------------
-- Pure GUI configuration (body).
------------------------------------------------------------------------------

package body Ui.Config
is

   function Engine_Config (Depth : Positive := 3) return Config_Type is
      C : Config_Type := Default_Config;
   begin
      C.Vs_Engine := True;
      C.Engine_Depth := Depth;
      return C;
   end Engine_Config;

end Ui.Config;
