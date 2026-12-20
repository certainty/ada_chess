------------------------------------------------------------------------------
-- GUI resources (body).
------------------------------------------------------------------------------

package body Ui.Resources
is

   Sprite_Path : constant String := "assets/pieces-sprite.png";
   Font_Path   : constant String := "assets/JetBrainsMono-Regular.ttf";

   overriding procedure Initialize (R : in out Resources_Type) is
   begin
      -- Without a ready window there is no GL context; skip loading
      -- rather than calling into raylib with an uninitialized platform.
      if Raylib.IsWindowReady then
         R.Sheet := Raylib.LoadTexture (Sprite_Path);
         Raylib.SetTextureFilter (R.Sheet, Raylib.TEXTURE_FILTER_POINT);
         R.UI_Font := Raylib.LoadFontEx (Font_Path, 32, null, 0);
         R.Loaded := True;
      end if;
   end Initialize;

   overriding procedure Finalize (R : in out Resources_Type) is
   begin
      if R.Loaded then
         Raylib.UnloadFont (R.UI_Font);
         Raylib.UnloadTexture (R.Sheet);
         R.Loaded := False;
      end if;
   end Finalize;

end Ui.Resources;
