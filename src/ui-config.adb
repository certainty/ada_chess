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

   -- Engine strength presets (1-10). Clamps to valid range.
   function Level_Config (Level : Positive) return Config_Type is
      C   : Config_Type := Default_Config;
      Lvl : constant Positive := Positive'Min (Level, 10);
   begin
      C.Vs_Engine := True;
      case Lvl is
         when 1 =>
            C.Engine_Depth   := 1;
            C.Engine_Time_MS := 50;
            C.Use_Book       := False;
         when 2 =>
            C.Engine_Depth   := 1;
            C.Engine_Time_MS := 100;
            C.Use_Book       := False;
         when 3 =>
            C.Engine_Depth   := 2;
            C.Engine_Time_MS := 200;
            C.Use_Book       := False;
         when 4 =>
            C.Engine_Depth   := 2;
            C.Engine_Time_MS := 500;
            C.Use_Book       := True;
         when 5 =>
            C.Engine_Depth   := 3;
            C.Engine_Time_MS := 500;
            C.Use_Book       := True;
         when 6 =>
            C.Engine_Depth   := 4;
            C.Engine_Time_MS := 1000;
            C.Use_Book       := True;
         when 7 =>
            C.Engine_Depth   := 5;
            C.Engine_Time_MS := 1000;
            C.Use_Book       := True;
         when 8 =>
            C.Engine_Depth   := 6;
            C.Engine_Time_MS := 2000;
            C.Use_Book       := True;
         when 9 =>
            C.Engine_Depth   := 8;
            C.Engine_Time_MS := 3000;
            C.Use_Book       := True;
         when others =>  -- 10+
            C.Engine_Depth   := 99;
            C.Engine_Time_MS := 5000;
            C.Use_Book       := True;
      end case;
      return C;
   end Level_Config;

end Ui.Config;
