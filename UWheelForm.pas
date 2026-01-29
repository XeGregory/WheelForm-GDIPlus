unit UWheelForm;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Classes, Vcl.Forms,
  Vcl.ExtCtrls, Vcl.Controls, Vcl.Graphics, Vcl.StdCtrls, GDIPAPI, GDIPOBJ,
  GDIPUTIL, Math, Vcl.Dialogs, system.Types;

type
  TForm1 = class(TForm)
    PaintBox1: TPaintBox;
    Timer1: TTimer;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure PaintBox1Paint(Sender: TObject);
    procedure Timer1Timer(Sender: TObject);
    procedure PaintBox1MouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure PaintBox1MouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure PaintBox1MouseMove(Sender: TObject; Shift: TShiftState; X,
      Y: Integer);
  private
    GdiToken: ULONG_PTR;
    Angle: Double;
    Speed: Double;
    SliceCount: Integer;
    Labels: TArray<string>;
    IsSpinning: Boolean;

    // palette de couleurs (R,G,B)
    PaletteR: TArray<Integer>;
    PaletteG: TArray<Integer>;
    PaletteB: TArray<Integer>;

    // boutons dessinés
    BtnStartRect, BtnStopRect: TRect;
    BtnHoverIndex: Integer; // -1 none, 0 start, 1 stop
    BtnDownIndex: Integer;  // -1 none, 0 start, 1 stop

    procedure DoStart;
    procedure DoStop;
    function HitTestButton(const P: TPoint): Integer;
    procedure DrawWheel(g: TGPGraphics; cx, cy, r: Integer);
    function WinningIndex: Integer;
  public
  end;

var
  Form1: TForm1;

implementation

{$R *.dfm}

{ ----------------- Helpers GDI+ ----------------- }

function MakePointF(X, Y: Single): TGPPointF;
begin
  Result.X := X;
  Result.Y := Y;
end;

function MakePointFArray(const pts: array of TGPPointF): TArray<TGPPointF>;
var
  i: Integer;
begin
  SetLength(Result, Length(pts));
  for i := 0 to High(pts) do
    Result[i] := pts[i];
end;

function MakeRectF(X, Y, W, H: Single): TGPRectF;
begin
  Result.X := X;
  Result.Y := Y;
  Result.Width := W;
  Result.Height := H;
end;

procedure AddRoundedRectToPath(path: TGPGraphicsPath; X, Y, W, H, Radius: Single);
var
  d: Single;
begin
  if Radius <= 0 then
  begin
    path.AddRectangle(MakeRectF(X, Y, W, H));
    Exit;
  end;
  d := Radius * 2;
  path.AddArc(X, Y, d, d, 180, 90);
  path.AddArc(X + W - d, Y, d, d, 270, 90);
  path.AddArc(X + W - d, Y + H - d, d, d, 0, 90);
  path.AddArc(X, Y + H - d, d, d, 90, 90);
  path.CloseFigure;
end;

procedure FillRoundedRectangle(g: TGPGraphics; brush: TGPBrush; X, Y, W, H, Radius: Single);
var
  path: TGPGraphicsPath;
begin
  path := TGPGraphicsPath.Create;
  try
    AddRoundedRectToPath(path, X, Y, W, H, Radius);
    g.FillPath(brush, path);
  finally
    path.Free;
  end;
end;

procedure DrawRoundedRectangle(g: TGPGraphics; pen: TGPPen; X, Y, W, H, Radius: Single);
var
  path: TGPGraphicsPath;
begin
  path := TGPGraphicsPath.Create;
  try
    AddRoundedRectToPath(path, X, Y, W, H, Radius);
    g.DrawPath(pen, path);
  finally
    path.Free;
  end;
end;

{ ----------------- Fin helpers ----------------- }

procedure TForm1.FormCreate(Sender: TObject);
var
  si: TGdiplusStartupInput;
begin
  Randomize;
  si.GdiplusVersion := 1;
  GdiplusStartup(GdiToken, @si, nil);

  SliceCount := 8;
  SetLength(Labels, SliceCount);
  Labels[0] := '100';
  Labels[1] := '200';
  Labels[2] := '300';
  Labels[3] := '400';
  Labels[4] := '500';
  Labels[5] := '600';
  Labels[6] := '700';
  Labels[7] := '800';

  // Initialisation de la palette (8 couleurs harmonisées)
  SetLength(PaletteR, SliceCount);
  SetLength(PaletteG, SliceCount);
  SetLength(PaletteB, SliceCount);

  // Palette choisie : rouge, orange, jaune, vert, turquoise, bleu, violet, rose
  PaletteR[0] := 220; PaletteG[0] :=  80; PaletteB[0] :=  80;  // rouge
  PaletteR[1] := 240; PaletteG[1] := 150; PaletteB[1] :=  60;  // orange
  PaletteR[2] := 245; PaletteG[2] := 220; PaletteB[2] :=  80;  // jaune
  PaletteR[3] := 140; PaletteG[3] := 200; PaletteB[3] :=  80;  // vert
  PaletteR[4] :=  80; PaletteG[4] := 190; PaletteB[4] := 180;  // turquoise
  PaletteR[5] :=  70; PaletteG[5] := 130; PaletteB[5] := 220;  // bleu
  PaletteR[6] := 160; PaletteG[6] := 100; PaletteB[6] := 220;  // violet
  PaletteR[7] := 220; PaletteG[7] := 100; PaletteB[7] := 160;  // rose

  Angle := 0;
  Speed := 0;
  IsSpinning := False;

  BtnHoverIndex := -1;
  BtnDownIndex := -1;

  Timer1.Interval := 16;
  Timer1.Enabled := False;
end;

procedure TForm1.FormDestroy(Sender: TObject);
begin
  Timer1.Enabled := False;
  GdiplusShutdown(GdiToken);
end;

procedure TForm1.DoStart;
begin
  Speed := 18 + Random * 12;
  IsSpinning := True;
  Timer1.Enabled := True;
end;

procedure TForm1.DoStop;
begin
  Speed := Max(0.5, Speed * 0.25);
end;

function TForm1.HitTestButton(const P: TPoint): Integer;
begin
  if PtInRect(BtnStartRect, P) then Exit(0);
  if PtInRect(BtnStopRect, P) then Exit(1);
  Result := -1;
end;

procedure TForm1.Timer1Timer(Sender: TObject);
begin
  if IsSpinning then
  begin
    Angle := Angle + Speed;
    Angle := Angle - Floor(Angle / 360) * 360;
    Speed := Speed * 0.98;
    if Speed < 0.20 then
    begin
      Speed := 0;
      IsSpinning := False;
      Timer1.Enabled := False;
    end;
    PaintBox1.Invalidate;
  end;
end;

function TForm1.WinningIndex: Integer;
var
  sweep: Double;
  a: Double;
  idx: Integer;
begin
  sweep := 360 / SliceCount;
  a := (270 - Angle);
  a := a - Floor(a / 360) * 360;
  idx := Floor(a / sweep);
  Result := (idx + SliceCount) mod SliceCount;
end;

procedure TForm1.DrawWheel(g: TGPGraphics; cx, cy, r: Integer);
var
  i: Integer;
  startA, sweepA: Double;
  baseR, baseG, baseB: Integer;
  grad: TGPLinearGradientBrush;
  penSep, penOutline, penHalo: TGPPen;
  font: TGPFont;
  textBrush, centerBrush, glossBrush: TGPSolidBrush;
  mat: TGPMatrix;
  txt: WideString;
  layout: TGPRectF;
  sf: TGPStringFormat;
  centerR: Integer;
  idxWinner: Integer;
  angMid: Double;
  sepStartRad: Double;
  ptsArrow: TArray<TGPPointF>;
  arrowBrush: TGPSolidBrush;
  arrowPen: TGPPen;
  angRad: Double;
  outerR, baseRarrow: Integer;
  px, py, bx1, by1, bx2, by2: Double;
  spreadDeg, b1Rad, b2Rad: Double;
begin
  g.SetSmoothingMode(SmoothingModeAntiAlias);
  sweepA := 360 / SliceCount;
  startA := Angle;

  for i := 0 to SliceCount - 1 do
  begin
    baseR := PaletteR[i];
    baseG := PaletteG[i];
    baseB := PaletteB[i];

    grad := TGPLinearGradientBrush.Create(MakePointF(cx, cy - r), MakePointF(cx, cy + r),
      MakeColor(255, baseR, baseG, baseB),
      MakeColor(255, Max(0, baseR - 30), Max(0, baseG - 30), Max(0, baseB - 30)));
    try
      if (not IsSpinning) and (i = WinningIndex) then
      begin
        grad.SetLinearColors(MakeColor(255, Min(255, baseR + 30), Min(255, baseG + 30), Min(255, baseB + 30)),
                             MakeColor(255, Max(0, baseR - 10), Max(0, baseG - 10), Max(0, baseB - 10)));
      end;

      g.FillPie(grad, cx - r, cy - r, r * 2, r * 2, startA, sweepA);
    finally
      grad.Free;
    end;

    // séparateur
    penSep := TGPPen.Create(MakeColor(200, 255, 255, 255), 1);
    try
      sepStartRad := DegToRad(startA);
      g.DrawLine(penSep,
        MakePointF(cx + r * Cos(sepStartRad), cy + r * Sin(sepStartRad)),
        MakePointF(cx + (r * 0.15) * Cos(sepStartRad), cy + (r * 0.15) * Sin(sepStartRad)));
    finally
      penSep.Free;
    end;

    // texte orienté
    font := TGPFont.Create('Segoe UI', Max(10, Round(r * 0.08)), FontStyleBold, UnitPixel);
    textBrush := TGPSolidBrush.Create(MakeColor(255, 255, 255, 255));
    sf := TGPStringFormat.Create;
    try
      sf.SetAlignment(StringAlignmentCenter);
      sf.SetLineAlignment(StringAlignmentCenter);

      mat := TGPMatrix.Create;
      try
        g.GetTransform(mat);
        g.TranslateTransform(cx, cy);
        g.RotateTransform(startA + sweepA / 2);

        txt := Labels[i] + ' €';
        layout := MakeRectF(r * 0.45, -Round(r * 0.06), r * 0.8, Round(r * 0.12));

        // ombre du texte
        g.TranslateTransform(1, 1);
        var shadowBrush := TGPSolidBrush.Create(MakeColor(160, 0, 0, 0));
        try
          g.DrawString(txt, Length(txt), font, layout, sf, shadowBrush);
        finally
          shadowBrush.Free;
        end;

        g.SetTransform(mat);
        g.TranslateTransform(cx, cy);
        g.RotateTransform(startA + sweepA / 2);

        // texte principal
        g.DrawString(txt, Length(txt), font, layout, sf, textBrush);

        g.SetTransform(mat);
      finally
        mat.Free;
      end;
    finally
      sf.Free;
      font.Free;
      textBrush.Free;
    end;

    startA := startA + sweepA;
  end;

  // contour principal
  penOutline := TGPPen.Create(MakeColor(255, 40, 40, 40), 2);
  try
    g.DrawEllipse(penOutline, cx - r, cy - r, r * 2, r * 2);
  finally
    penOutline.Free;
  end;

  // centre glossy
  centerR := Round(r * 0.18);
  centerBrush := TGPSolidBrush.Create(MakeColor(255, 245, 245, 245));
  try
    g.FillEllipse(centerBrush, cx - centerR, cy - centerR, centerR * 2, centerR * 2);
  finally
    centerBrush.Free;
  end;
  glossBrush := TGPSolidBrush.Create(MakeColor(120, 255, 255, 255));
  try
    g.FillEllipse(glossBrush, cx - Round(centerR * 0.6), cy - Round(centerR * 0.8),
      Round(centerR * 1.2), Round(centerR * 0.6));
  finally
    glossBrush.Free;
  end;

  // petit contour du centre
  penSep := TGPPen.Create(MakeColor(200, 120, 120, 120), 1);
  try
    g.DrawEllipse(penSep, cx - centerR, cy - centerR, centerR * 2, centerR * 2);
  finally
    penSep.Free;
  end;

  if (not IsSpinning) then
  begin
    idxWinner := WinningIndex;
    angMid := Angle + idxWinner * sweepA + sweepA / 2;
    penHalo := TGPPen.Create(MakeColor(120, 255, 220, 80), 12);
    try
      penHalo.SetLineJoin(LineJoinRound);
      g.DrawArc(penHalo, cx - r - 6, cy - r - 6, (r + 6) * 2, (r + 6) * 2,
        angMid - sweepA / 2, sweepA);
    finally
      penHalo.Free;
    end;
  end;

  if (not IsSpinning) then
  begin
    idxWinner := WinningIndex;
    angMid := Angle + idxWinner * sweepA + sweepA / 2;
    angRad := DegToRad(angMid);
    outerR := r + 12;
    baseRarrow := r - Round(r * 0.12);
    px := cx + outerR * Cos(angRad);
    py := cy + outerR * Sin(angRad);

    spreadDeg := 10;
    b1Rad := DegToRad(angMid - spreadDeg);
    b2Rad := DegToRad(angMid + spreadDeg);
    bx1 := cx + baseRarrow * Cos(b1Rad);
    by1 := cy + baseRarrow * Sin(b1Rad);
    bx2 := cx + baseRarrow * Cos(b2Rad);
    by2 := cy + baseRarrow * Sin(b2Rad);

    SetLength(ptsArrow, 3);
    ptsArrow[0] := MakePointF(px, py);
    ptsArrow[1] := MakePointF(bx1, by1);
    ptsArrow[2] := MakePointF(bx2, by2);

    arrowBrush := TGPSolidBrush.Create(MakeColor(255, 255, 220, 80));
    arrowPen := TGPPen.Create(MakeColor(255, 60, 60, 60), 1);
    try
      g.FillPolygon(arrowBrush, PGPPoint(@ptsArrow[0]), Length(ptsArrow));
      g.DrawPolygon(arrowPen, PGPPoint(@ptsArrow[0]), Length(ptsArrow));
    finally
      arrowBrush.Free;
      arrowPen.Free;
    end;
  end;
end;

procedure TForm1.PaintBox1Paint(Sender: TObject);
var
  bmp: TBitmap;
  g: TGPGraphics;
  cx, cy, r: Integer;
  btnW, btnH, gap: Integer;
  btnX1, btnX2, btnY: Integer;
  btnColor: TColor;
  txt: string;
  rc: TRect;
  penClr: TGPPen;
  btnGrad: TGPLinearGradientBrush;
  gCanvas: TGPGraphics;
  baseRStart, baseGStart, baseBStart: Integer;
  baseRStop, baseGStop, baseBStop: Integer;
  delta: Integer;
  startColor, stopColor: TColor;
begin
  bmp := TBitmap.Create;
  try
    bmp.SetSize(PaintBox1.Width, PaintBox1.Height);
    bmp.Canvas.Brush.Color := clWhite;
    bmp.Canvas.FillRect(Rect(0, 0, bmp.Width, bmp.Height));

    g := TGPGraphics.Create(bmp.Canvas.Handle);
    try
      cx := bmp.Width div 2;
      cy := bmp.Height div 2 - 20;
      r := Min(cx, cy) - 40;
      DrawWheel(g, cx, cy, r);
    finally
      g.Free;
    end;

    // boutons
    btnW := 120; btnH := 36; gap := 16;
    btnY := bmp.Height - btnH - 16;
    btnX1 := (bmp.Width div 2) - btnW - (gap div 2);
    btnX2 := (bmp.Width div 2) + (gap div 2);

    BtnStartRect := Rect(btnX1, btnY, btnX1 + btnW, btnY + btnH);
    BtnStopRect := Rect(btnX2, btnY, btnX2 + btnW, btnY + btnH);

    // --- Préparer couleurs de boutons à partir de la palette ---
    // Start -> index 3 (vert), Stop -> index 0 (rouge)
    baseRStart := PaletteR[3]; baseGStart := PaletteG[3]; baseBStart := PaletteB[3];
    baseRStop  := PaletteR[0]; baseGStop  := PaletteG[0]; baseBStop  := PaletteB[0];

    // Start état (hover / down)
    if BtnDownIndex = 0 then delta := 30
    else if BtnHoverIndex = 0 then delta := 15
    else delta := 0;
    startColor := RGB(
      Min(255, Max(0, baseRStart + delta)),
      Min(255, Max(0, baseGStart + delta)),
      Min(255, Max(0, baseBStart + delta))
    );

    // Dessin du bouton Start avec dégradé et contour
    gCanvas := TGPGraphics.Create(bmp.Canvas.Handle);
    try
      btnGrad := TGPLinearGradientBrush.Create(MakePointF(BtnStartRect.Left, BtnStartRect.Top),
        MakePointF(BtnStartRect.Left, BtnStartRect.Bottom),
        MakeColor(255, GetRValue(startColor), GetGValue(startColor), GetBValue(startColor)),
        MakeColor(255,
          Max(0, GetRValue(startColor)-30),
          Max(0, GetGValue(startColor)-30),
          Max(0, GetBValue(startColor)-30)));
      try
        FillRoundedRectangle(gCanvas, btnGrad, BtnStartRect.Left, BtnStartRect.Top,
          BtnStartRect.Width, BtnStartRect.Height, 8);
      finally
        btnGrad.Free;
      end;

      penClr := TGPPen.Create(MakeColor(255, 60, 60, 60), 1);
      try
        DrawRoundedRectangle(gCanvas, penClr, BtnStartRect.Left, BtnStartRect.Top,
          BtnStartRect.Width, BtnStartRect.Height, 8);
      finally
        penClr.Free;
      end;
    finally
      gCanvas.Free;
    end;

    // texte Start (TCanvas) avec fond transparent
    bmp.Canvas.Font.Name := 'Segoe UI';
    bmp.Canvas.Font.Size := 12;
    bmp.Canvas.Font.Style := [fsBold];
    txt := 'Start';
    rc := BtnStartRect;
    SetBkMode(bmp.Canvas.Handle, TRANSPARENT);
    DrawText(bmp.Canvas.Handle, PChar(txt), Length(txt), rc, DT_CENTER or DT_VCENTER or DT_SINGLELINE);
    SetBkMode(bmp.Canvas.Handle, OPAQUE);

    // Stop état (hover / down)
    if BtnDownIndex = 1 then delta := -10
    else if BtnHoverIndex = 1 then delta := 10
    else delta := 0;
    stopColor := RGB(
      Min(255, Max(0, baseRStop + delta)),
      Min(255, Max(0, baseGStop + delta)),
      Min(255, Max(0, baseBStop + delta))
    );

    // Dessin du bouton Stop avec couleur issue de la palette
    gCanvas := TGPGraphics.Create(bmp.Canvas.Handle);
    try
      btnGrad := TGPLinearGradientBrush.Create(MakePointF(BtnStopRect.Left, BtnStopRect.Top),
        MakePointF(BtnStopRect.Left, BtnStopRect.Bottom),
        MakeColor(255, GetRValue(stopColor), GetGValue(stopColor), GetBValue(stopColor)),
        MakeColor(255,
          Max(0, GetRValue(stopColor)-30),
          Max(0, GetGValue(stopColor)-30),
          Max(0, GetBValue(stopColor)-30)));
      try
        FillRoundedRectangle(gCanvas, btnGrad, BtnStopRect.Left, BtnStopRect.Top,
          BtnStopRect.Width, BtnStopRect.Height, 8);
      finally
        btnGrad.Free;
      end;

      penClr := TGPPen.Create(MakeColor(255, 60, 60, 60), 1);
      try
        DrawRoundedRectangle(gCanvas, penClr, BtnStopRect.Left, BtnStopRect.Top,
          BtnStopRect.Width, BtnStopRect.Height, 8);
      finally
        penClr.Free;
      end;
    finally
      gCanvas.Free;
    end;

    // texte Stop avec fond transparent
    txt := 'Stop';
    rc := BtnStopRect;
    SetBkMode(bmp.Canvas.Handle, TRANSPARENT);
    DrawText(bmp.Canvas.Handle, PChar(txt), Length(txt), rc, DT_CENTER or DT_VCENTER or DT_SINGLELINE);
    SetBkMode(bmp.Canvas.Handle, OPAQUE);

    PaintBox1.Canvas.Draw(0, 0, bmp);
  finally
    bmp.Free;
  end;
end;

procedure TForm1.PaintBox1MouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  idx: Integer;
begin
  idx := HitTestButton(Point(X, Y));
  if idx <> -1 then
  begin
    BtnDownIndex := idx;
    PaintBox1.Invalidate;
  end;
end;

procedure TForm1.PaintBox1MouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  idx: Integer;
begin
  idx := HitTestButton(Point(X, Y));
  if (BtnDownIndex <> -1) and (BtnDownIndex = idx) then
  begin
    if idx = 0 then DoStart else DoStop;
  end;
  BtnDownIndex := -1;
  PaintBox1.Invalidate;
end;

procedure TForm1.PaintBox1MouseMove(Sender: TObject; Shift: TShiftState; X,
  Y: Integer);
var
  idx: Integer;
begin
  idx := HitTestButton(Point(X, Y));
  if idx <> BtnHoverIndex then
  begin
    BtnHoverIndex := idx;
    PaintBox1.Invalidate;
  end;
end;

end.

